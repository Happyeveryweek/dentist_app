import 'package:flutter/material.dart';
import 'package:dentist_app_windows/theme/theme_context_extensions.dart';
import 'patient_sync_session.dart';
import 'sync_maintenance_page.dart';
import 'sync_runtime.dart';

class SyncStatusBanner extends StatefulWidget {
  const SyncStatusBanner({super.key, required this.child, this.navigatorKey});
  final Widget child;

  /// 横幅位于 Navigator 之上，点「去处理」时用它打开同步页。
  final GlobalKey<NavigatorState>? navigatorKey;
  @override
  State<SyncStatusBanner> createState() => _SyncStatusBannerState();
}

class _SyncStatusBannerState extends State<SyncStatusBanner> {
  PatientSyncSession? _session;
  @override
  void initState() {
    super.initState();
    SyncRuntime.instance.addListener(_changed);
    _bind();
  }

  void _bind() {
    final current = SyncRuntime.instance.session;
    if (identical(_session, current)) return;
    _session?.removeStateListener(_changed);
    _session = current is PatientSyncSession ? current : null;
    _session?.addStateListener(_changed);
  }

  void _changed() {
    _bind();
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    SyncRuntime.instance.removeListener(_changed);
    _session?.removeStateListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = _session;
    final blocked = session?.blockedMessage;
    final visibleBlock = blocked == legacyMissingRowMessage ? null : blocked;
    final message = SyncRuntime.instance.configurationRequiresRestart
        ? '配置或副本已改变，请关闭并重启应用。'
        : session == null
            ? (SyncRuntime.instance.requiresConfiguredSession &&
                    !SyncRuntime.instance.awaitingLogin
                ? 'MySQL 会话未就绪，已禁止使用旧数据源写入，请检查配置。'
                : null)
            : visibleBlock ??
                (session.repairPending
                    ? '同步恢复未完成，请前往同步维护继续处理。'
                    : session.offline
                        ? 'MySQL 主库离线，普通保存及 AI 录入已暂停'
                        : null);
    final emergencyMessage = session?.emergencyOfflineEnabled == true
        ? '应急离线录入中 · 数据尚未保存到 MySQL · 待回传 ${session!.emergencyPendingCount} 项'
        : session?.replicaRefreshPending == true
            ? '主库已保存，本地副本待更新，请前往同步页处理'
            : null;
    final displayMessage = emergencyMessage ?? message;
    final conflicts = session == null ? 0 : session.openConflicts;
    if (displayMessage == null && conflicts == 0) return widget.child;
    final colors = Theme.of(context).colorScheme;
    final tokens = context.tokens;
    final isOffline = session?.offline == true &&
        visibleBlock == null &&
        session?.repairPending != true &&
        !SyncRuntime.instance.configurationRequiresRestart;
    Widget strip(String text, Color background, Color foreground,
            {VoidCallback? onTap, String? action, bool compact = false}) =>
        Material(
          key: compact ? const ValueKey('offline-status-strip') : null,
          color: background,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: compact
                  ? const EdgeInsets.symmetric(horizontal: 16, vertical: 6)
                  : const EdgeInsets.all(10),
              child: Row(children: [
                Icon(Icons.warning_amber,
                    color: compact ? tokens.warning : foreground,
                    size: compact ? 18 : 24),
                const SizedBox(width: 8),
                Expanded(
                    child: Text(text,
                        style: TextStyle(
                            color: foreground,
                            fontSize: 13,
                            fontWeight: compact || action == null
                                ? FontWeight.normal
                                : FontWeight.w600))),
                if (action != null)
                  Text(action,
                      style: TextStyle(
                          color: compact ? tokens.primaryAccent : foreground,
                          fontSize: 13,
                          fontWeight: FontWeight.w600)),
              ]),
            ),
          ),
        );
    final strips = <Widget>[
      if (conflicts > 0)
        strip('有 $conflicts 条本机修改与主库冲突，其他修改已正常同步', tokens.errorContainer,
            tokens.error,
            action: '去处理 ›', onTap: () {
          final navigator =
              widget.navigatorKey?.currentState ?? Navigator.maybeOf(context);
          final current = session;
          if (navigator == null || current == null) return;
          navigator.push(MaterialPageRoute<void>(
              builder: (_) => SyncMaintenancePage(session: current)));
        }),
      if (displayMessage != null)
        strip(
            displayMessage,
            isOffline ? Colors.transparent : tokens.errorContainer,
            isOffline ? tokens.textMuted : colors.onErrorContainer,
            compact: isOffline,
            action: session == null ? null : '前往同步页 ›',
            onTap: session == null
                ? null
                : () {
                    final navigator = widget.navigatorKey?.currentState ??
                        Navigator.maybeOf(context);
                    if (navigator == null) return;
                    navigator.push(MaterialPageRoute<void>(
                        builder: (_) => SyncMaintenancePage(session: session)));
                  }),
    ];
    return ColoredBox(
        key: const ValueKey('sync-status-background'),
        color: Theme.of(context).scaffoldBackgroundColor,
        child: Column(children: [
          SafeArea(
              bottom: false,
              child: Column(mainAxisSize: MainAxisSize.min, children: strips)),
          Expanded(child: widget.child),
        ]));
  }
}

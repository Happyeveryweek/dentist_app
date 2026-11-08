import 'package:flutter/material.dart';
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
    final message =
        SyncRuntime.instance.configurationRequiresRestart
            ? '配置或副本已改变，请关闭并重启应用。'
            : SyncRuntime.instance.sessionInitializationError ??
                (session == null
                    ? null
                    : visibleBlock ??
                        (session.repairPending
                            ? '同步恢复未完成，请前往同步维护继续处理。'
                            : session.offline
                            ? 'MySQL 主库离线，普通保存及 AI 录入已暂停'
                            : null));
    final emergencyMessage =
        session?.emergencyOfflineEnabled == true
            ? '应急离线录入中 · 数据尚未保存到 MySQL · 待回传 ${session!.emergencyPendingCount} 项'
            : session?.replicaRefreshPending == true
            ? '主库已保存，本地副本待更新，请前往同步页处理'
            : null;
    final displayMessage = emergencyMessage ?? message;
    final conflicts = session == null ? 0 : session.openConflicts;
    if (displayMessage == null && conflicts == 0) return widget.child;
    final colors = Theme.of(context).colorScheme;
    final isOffline =
        session?.offline == true &&
        visibleBlock == null &&
        session?.repairPending != true &&
        SyncRuntime.instance.sessionInitializationError == null &&
        !SyncRuntime.instance.configurationRequiresRestart;
    Widget strip(
      String text,
      Color background,
      Color foreground, {
      VoidCallback? onTap,
      String? action,
    }) => Material(
      color: background,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            children: [
              Icon(Icons.warning_amber, color: foreground),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: foreground,
                    fontSize: 12,
                    height: 1.2,
                    fontWeight:
                        action == null ? FontWeight.normal : FontWeight.w600,
                  ),
                ),
              ),
              if (action != null)
                Text(
                  action,
                  style: TextStyle(
                    color: foreground,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    final strips = <Widget>[
      if (conflicts > 0)
        strip(
          '有 $conflicts 条本机修改与主库冲突，其他修改已正常同步',
          const Color(0xFFFCE8E6),
          const Color(0xFFB3261E),
          action: '去处理 ›',
          onTap: () {
            final navigator =
                widget.navigatorKey?.currentState ?? Navigator.maybeOf(context);
            final current = session;
            if (navigator == null || current == null) return;
            navigator.push(
              MaterialPageRoute<void>(
                builder: (_) => SyncMaintenancePage(session: current),
              ),
            );
          },
        ),
      if (displayMessage != null)
        strip(
          displayMessage,
          isOffline ? colors.surface : colors.errorContainer,
          isOffline ? const Color(0xFF8A5A00) : colors.onErrorContainer,
          action: session == null ? null : '前往同步页 ›',
          onTap:
              session == null
                  ? null
                  : () {
                    final navigator =
                        widget.navigatorKey?.currentState ??
                        Navigator.maybeOf(context);
                    if (navigator == null) return;
                    navigator.push(
                      MaterialPageRoute<void>(
                        builder: (_) => SyncMaintenancePage(session: session),
                      ),
                    );
                  },
        ),
    ];
    // 顶条背景延伸进状态栏；子树去掉 top padding，避免与各页
    // AppBar(toolbarHeight:0) / SafeArea 再叠一层状态栏空白。
    final statusBarColor =
        conflicts > 0
            ? const Color(0xFFFCE8E6)
            : (isOffline ? colors.surface : colors.errorContainer);
    return Column(
      children: [
        Material(
          color: statusBarColor,
          child: SafeArea(
            bottom: false,
            child: Column(mainAxisSize: MainAxisSize.min, children: strips),
          ),
        ),
        Expanded(
          child: MediaQuery.removePadding(
            context: context,
            removeTop: true,
            child: widget.child,
          ),
        ),
      ],
    );
  }
}

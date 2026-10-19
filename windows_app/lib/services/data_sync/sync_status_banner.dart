import 'package:flutter/material.dart';
import 'patient_sync_session.dart';
import 'sync_runtime.dart';
import '../../theme/theme_context_extensions.dart';

class SyncStatusBanner extends StatefulWidget {
  const SyncStatusBanner({super.key, required this.child});
  final Widget child;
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
    final message = SyncRuntime.instance.configurationRequiresRestart
        ? '配置或副本已改变，请关闭并重启应用。'
        : session == null
            ? (SyncRuntime.instance.requiresConfiguredSession
                ? 'MySQL 会话未就绪，已禁止使用旧数据源写入，请检查配置。'
                : null)
            : session.blockedMessage ??
                (session.repairPending
                    ? '同步恢复未完成，请前往同步维护继续处理。'
                    : session.offline
                        ? '已降级到本地 SQLite 副本，尽量不要录入。必要录入会持久保存，原账号登录且 MySQL 恢复后自动回传。'
                        : null);
    if (message == null) return widget.child;
    final colors = Theme.of(context).colorScheme;
    final isOffline = session?.offline == true &&
        session?.blockedMessage == null &&
        session?.repairPending != true &&
        !SyncRuntime.instance.configurationRequiresRestart;
    final background = isOffline ? context.tokens.warningContainer : colors.errorContainer;
    final foreground = isOffline ? context.tokens.warning : colors.onErrorContainer;
    return Column(children: [
      Material(
          color: background,
          child: SafeArea(
              bottom: false,
              child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Row(children: [
                    Icon(Icons.warning_amber, color: foreground),
                    const SizedBox(width: 8),
                    Expanded(
                        child: Text(message,
                            style: TextStyle(
                                color: foreground, fontSize: 13)))
                  ])))),
      Expanded(child: widget.child),
    ]);
  }
}

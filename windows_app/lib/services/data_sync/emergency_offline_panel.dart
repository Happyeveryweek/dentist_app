import 'package:flutter/material.dart';
import '../../widgets/themed_dialog_shell.dart';
import 'patient_sync_session.dart';
import 'sync_protocol.dart';
import 'sync_runtime.dart';
import '../../theme/theme_context_extensions.dart';
import 'sync_maintenance_widgets.dart';

/// 应急授权只在当前会话有效；导航、检查和取消均不产生授权。
class EmergencyOfflinePanel extends StatefulWidget {
  const EmergencyOfflinePanel(
      {super.key, required this.session, this.compact = false});
  final PatientSyncSession session;
  final bool compact;
  @override
  State<EmergencyOfflinePanel> createState() => _EmergencyOfflinePanelState();
}

class _EmergencyOfflinePanelState extends State<EmergencyOfflinePanel> {
  bool _busy = false;
  String? _notice;

  @override
  void initState() {
    super.initState();
    widget.session.addStateListener(_changed);
    SyncRuntime.instance.addListener(_changed);
  }

  @override
  void dispose() {
    widget.session.removeStateListener(_changed);
    SyncRuntime.instance.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  String? get _disabledReason {
    final session = widget.session;
    if (!identical(SyncRuntime.instance.session, session) ||
        SyncRuntime.instance.configurationRequiresRestart) {
      return '连接已改变，请重新打开页面';
    }
    if (!session.authenticatedForMaintenance) return '请先登录当前主库账号';
    if (!session.readyForRead ||
        session.repairPending ||
        session.blockedMessage != null) {
      return '请先完成副本初始化或恢复处理';
    }
    if (!session.offline && !session.emergencyOfflineEnabled) {
      return '主库连接正常，请使用在线保存';
    }
    return null;
  }

  Future<void> _enable() async {
    if (_busy || _disabledReason != null) return;
    setState(() {
      _busy = true;
      _notice = null;
    });
    var checking = false;
    String? status;
    Future<void> confirm(StateSetter update, BuildContext dialogContext) async {
      if (checking) return;
      update(() {
        checking = true;
        status = '正在检测 MySQL 连接与权限，请稍候…';
      });
      try {
        await widget.session.enableEmergencyOffline();
        if (!dialogContext.mounted) return;
        update(() => checking = false);
        Navigator.pop(dialogContext, true);
      } catch (error) {
        status = error is SyncProtocolException
            ? error.message
            : '检测失败，未开启应急离线录入，请检查连接后重试。';
      } finally {
        if (dialogContext.mounted && checking) update(() => checking = false);
      }
    }

    try {
      final enabled = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, update) => PopScope(
            canPop: !checking,
            child: ThemedDialogShell(
              width: 480,
              header: ThemedDialogHeader(
                icon: Icons.cloud_off_rounded,
                title: '开启应急离线录入？',
                subtitle: '主库不可用时临时使用',
                badge: '应急',
                closeEnabled: !checking,
                onClose: () => Navigator.pop(dialogContext, false),
              ),
              body: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('手动新增、编辑和删除将暂存在本机，恢复联网后回传。',
                        style: TextStyle(height: 1.6)),
                    const SizedBox(height: 12),
                    const Text('AI 拍照录入仍需联网。恢复连接、重启、退出登录或切换主库后，应急授权失效。',
                        style: TextStyle(height: 1.6)),
                    ThemedDialogTip(
                        status ?? '确认后将检查连接与权限；如果 MySQL 已恢复，将继续使用在线保存。'),
                    if (checking)
                      const Padding(
                          padding: EdgeInsets.only(top: 12),
                          child: LinearProgressIndicator()),
                  ],
                ),
              ),
              footer: ThemedDialogFooter(
                cancelEnabled: !checking,
                primaryEnabled: !checking,
                onCancel: () => Navigator.pop(dialogContext, false),
                cancelLabel: '取消',
                primaryLabel: checking
                    ? '检测中…'
                    : status == null
                        ? '确认开启'
                        : '重新检测',
                onPrimary: () => confirm(update, dialogContext),
              ),
            ),
          ),
        ),
      );
      if (enabled == true && mounted) {
        _notice = '已开启应急离线录入，数据暂存在本机；恢复连接、重启、退出登录或切换主库后授权失效。';
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    final active = session.emergencyOfflineEnabled;
    final colors = Theme.of(context).colorScheme;
    if (widget.compact) {
      final reason = _disabledReason;
      final button = SyncMaintenanceAction(
          label: active ? '停止应急录入' : '开启应急离线录入',
          onPressed: _busy
              ? null
              : active
                  ? session.disableEmergencyOffline
                  : reason != null
                      ? null
                      : _enable);
      final description =
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('应急离线录入',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
        const SizedBox(height: 3),
        Text(
            active
                ? '数据尚未保存到 MySQL · 待回传 ${session.emergencyPendingCount} 项'
                : reason ?? '仅在主库不可用时手动开启，AI 拍照录入仍需联网。',
            style: TextStyle(
                fontSize: 12, height: 1.6, color: context.tokens.textMuted)),
        if (_notice != null)
          Text(_notice ?? '',
              style: TextStyle(fontSize: 12, color: context.tokens.textMuted)),
      ]);
      return Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          decoration: BoxDecoration(
              color: context.tokens.mutedBackground,
              border: Border.all(color: context.tokens.border),
              borderRadius:
                  BorderRadius.circular(context.tokens.smallBorderRadius)),
          child: LayoutBuilder(builder: (context, constraints) {
            final narrow = constraints.maxWidth /
                    (MediaQuery.textScalerOf(context).scale(14) / 14) <
                620;
            final content =
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(Icons.shield_outlined,
                  size: 23, color: context.tokens.primaryAccent),
              const SizedBox(width: 12),
              Expanded(child: description),
              if (!narrow) ...[const SizedBox(width: 16), button],
            ]);
            return narrow
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [content, const SizedBox(height: 12), button])
                : content;
          }));
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('应急离线录入', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Text(active
                ? '应急离线录入中 · 数据尚未保存到 MySQL · 待回传 ${session.emergencyPendingCount} 项'
                : '默认只允许保存到 MySQL。主库不可用时，可手动开启应急录入；AI 拍照录入始终需要联网。'),
            const SizedBox(height: 12),
            if (active)
              OutlinedButton(
                onPressed: _busy ? null : session.disableEmergencyOffline,
                child: const Text('停止应急录入'),
              )
            else
              FilledButton.tonal(
                onPressed: _busy || _disabledReason != null ? null : _enable,
                child: const Text('开启应急离线录入'),
              ),
            if (!active && _disabledReason != null)
              Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(_disabledReason!,
                      style: TextStyle(color: colors.onSurfaceVariant))),
            if (_notice != null)
              Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(_notice!)),
          ],
        ),
      ),
    );
  }
}

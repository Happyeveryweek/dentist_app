import 'package:flutter/material.dart';
import '../../widgets/confirm_dialogs.dart';
import 'patient_sync_session.dart';
import 'sync_protocol.dart';
import 'sync_runtime.dart';
import 'sync_maintenance_widgets.dart';

/// 应急授权只在当前会话有效；导航、检查和取消均不产生授权。
class EmergencyOfflinePanel extends StatefulWidget {
  const EmergencyOfflinePanel({
    super.key,
    required this.session,
    this.compact = false,
  });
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
        status =
            error is SyncProtocolException
                ? error.message
                : '检测失败，未开启应急离线录入，请检查连接后重试。';
      } finally {
        if (dialogContext.mounted && checking) update(() => checking = false);
      }
    }

    try {
      final enabled =
          widget.compact
              ? await showModalBottomSheet<bool>(
                context: context,
                isScrollControlled: true,
                useSafeArea: true,
                isDismissible: false,
                enableDrag: false,
                backgroundColor: Theme.of(context).colorScheme.surface,
                constraints: const BoxConstraints(maxWidth: 600),
                shape: const RoundedRectangleBorder(
                  borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
                ),
                clipBehavior: Clip.antiAlias,
                builder:
                    (dialogContext) => StatefulBuilder(
                      builder:
                          (context, update) => PopScope(
                            canPop: !checking,
                            child: SyncMaintenanceSheet(
                              title: '开启应急离线录入？',
                              subtitle: '仅在当前账号和本次运行期间有效。',
                              description:
                                  status ?? '手动新增、编辑和删除将暂存在本机，恢复联网后回传。',
                              notes: const [
                                'AI 拍照录入仍需联网。',
                                '恢复连接、重启、退出登录或切换主库后，应急授权失效。',
                              ],
                              confirmLabel:
                                  checking
                                      ? '检测中…'
                                      : status == null
                                      ? '确认开启'
                                      : '重新检测',
                              icon:
                                  checking
                                      ? Icons.sync
                                      : Icons.cloud_off_rounded,
                              enabled: !checking,
                              onCancel:
                                  () => Navigator.pop(dialogContext, false),
                              onConfirm: () => confirm(update, dialogContext),
                            ),
                          ),
                    ),
              )
              : await showDialog<bool>(
                context: context,
                barrierDismissible: false,
                builder:
                    (dialogContext) => StatefulBuilder(
                      builder:
                          (context, update) => PopScope(
                            canPop: !checking,
                            child: IgnorePointer(
                              ignoring: checking,
                              child: ModernDeleteDialog(
                                title: '开启应急离线录入？',
                                message:
                                    status ??
                                    '手动新增、编辑和删除将暂存在本机，恢复联网后回传。\n\nAI 拍照录入仍需联网。恢复连接、重启、退出登录或切换主库后，应急授权失效。',
                                confirmText:
                                    checking
                                        ? '检测中…'
                                        : status == null
                                        ? '确认开启'
                                        : '重新检测',
                                cancelText: '取消',
                                onCancel:
                                    () => Navigator.pop(dialogContext, false),
                                onConfirm: () => confirm(update, dialogContext),
                                icon:
                                    checking
                                        ? Icons.sync
                                        : Icons.cloud_off_rounded,
                                accentColor:
                                    Theme.of(context).colorScheme.primary,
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
      final action = SyncMaintenanceAction(
        label: active ? '停止应急录入' : '开启应急录入',
        onPressed:
            _busy
                ? null
                : active
                ? session.disableEmergencyOffline
                : reason != null
                ? null
                : _enable,
      );
      final largeText = MediaQuery.textScalerOf(context).scale(14) > 18.9;
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: colors.surfaceContainerLow,
          border: Border.all(
            color: colors.outlineVariant.withValues(alpha: .4),
          ),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Icon(
                    Icons.shield_outlined,
                    size: 20,
                    color: colors.primary,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Expanded(
                            child: Text(
                              '应急离线录入',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          if (!largeText) ...[const SizedBox(width: 8), action],
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        active
                            ? '数据尚未保存到 MySQL · 待回传 ${session.emergencyPendingCount} 项'
                            : reason ?? '主库不可用时可手动开启，AI 拍照录入仍需联网。',
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.7,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (largeText) ...[const SizedBox(height: 12), action],
            if (_notice != null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(
                  _notice ?? '',
                  style: TextStyle(
                    fontSize: 12,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
          ],
        ),
      );
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('应急离线录入', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Text(
              active
                  ? '应急离线录入中 · 数据尚未保存到 MySQL · 待回传 ${session.emergencyPendingCount} 项'
                  : '默认只允许保存到 MySQL。主库不可用时，可手动开启应急录入；AI 拍照录入始终需要联网。',
            ),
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
                child: Text(
                  _disabledReason!,
                  style: TextStyle(color: colors.onSurfaceVariant),
                ),
              ),
            if (_notice != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_notice!),
              ),
          ],
        ),
      ),
    );
  }
}

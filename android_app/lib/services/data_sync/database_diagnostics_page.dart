import 'package:flutter/material.dart';

import '../../features/settings/widgets/global_sync_source_panel.dart';
import 'sync_session_factory.dart';

/// Shown only when a configured session cannot open (broken profile / structure).
/// Fresh installs without sync_profile_v2.json use [FirstRunDatasourcePage] instead.
class DatabaseDiagnosticsPage extends StatelessWidget {
  const DatabaseDiagnosticsPage({super.key});

  static const _page = Color(0xFFF3EFF5);
  static const _card = Color(0xFFFEFDFE);
  static const _muted = Color(0xFFF6F0F6);
  static const _border = Color(0xFFE9DFEA);
  static const _primary = Color(0xFF9A78A8);
  static const _primaryStrong = Color(0xFF795587);
  static const _text = Color(0xFF302A35);
  static const _textMuted = Color(0xFF7D7185);
  static const _warning = Color(0xFF8F6215);
  static const _warningBg = Color(0xFFFFF4E0);

  @override
  Widget build(BuildContext context) {
    final warning = SyncSessionFactory.configurationWarning ??
        '会话无法打开，业务录入已暂停。';
    return Scaffold(
      backgroundColor: _page,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Container(
              constraints: const BoxConstraints(maxWidth: 480),
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: _card,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: _border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: _warningBg,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(Icons.warning_amber_rounded,
                            color: _warning, size: 24),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              '数据库诊断',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                                color: _text,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              '$warning 此页仅在配置损坏、结构异常或主库/副本不可用时出现，不是首次安装引导。',
                              style: const TextStyle(
                                fontSize: 13,
                                height: 1.55,
                                color: _textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  const _Bullet('不会自动切换旧库或清空损坏副本。'),
                  const _Bullet('若队列无法读取，禁止覆盖重建，请先保留原文件。'),
                  const _Bullet('修复后请完整关闭并重新启动。'),
                  const SizedBox(height: 18),
                  FilledButton(
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const Scaffold(
                            body: SafeArea(child: GlobalSyncSourcePanel()),
                          ),
                        ),
                      );
                    },
                    style: FilledButton.styleFrom(
                      backgroundColor: _primary,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    child: const Text('打开数据源配置'),
                  ),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: _muted,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: _border),
                    ),
                    child: const Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.shield_outlined,
                            size: 16, color: _primaryStrong),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '若只是新设备尚未配置，应进入「首次数据源配置」，而不是本诊断页。',
                            style: TextStyle(
                              fontSize: 11,
                              height: 1.5,
                              color: _textMuted,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Bullet extends StatelessWidget {
  const _Bullet(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: SizedBox(
              width: 6,
              height: 6,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Color(0xFF9A78A8),
                  shape: BoxShape.circle,
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                fontSize: 13,
                height: 1.5,
                color: Color(0xFF302A35),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

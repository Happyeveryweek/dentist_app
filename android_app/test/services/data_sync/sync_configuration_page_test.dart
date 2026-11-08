import 'package:dentist_app/services/data_sync/sync_protocol.dart';
import 'package:dentist_app/services/data_sync/sync_configuration.dart';
import 'package:dentist_app/services/data_sync/sync_configuration_page.dart';
import 'package:dentist_app/services/data_sync/sync_session_factory.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Store extends SyncConfigurationStore {
  _Store(this.raw) : super('unused');
  final Map<String, Object?>? raw;
  @override
  Future<Map<String, Object?>?> read() async => raw;
}

const _saved = <String, Object?>{
  'selected_source': 'mysql_primary',
  'mysql_reconnect_interval_seconds': 30,
  'mysql': {
    'host': 'localhost',
    'port': 3306,
    'database': 'clinic',
    'user': 'database-user',
    'password_ref': 'mysql_primary_v2',
  },
  'standalone_sqlite_path': '',
};

class _Configuration extends SyncConfigurationService {
  _Configuration([Map<String, Object?>? raw])
    : super(
        store: _Store(raw),
        readCredential: (_) async => 'stored-secret',
        writeCredential: (_, _) async {},
      );
  SyncMysqlTarget? savedTarget;
  String? savedStandalone;
  SyncMysqlTarget? testedTarget;
  int? reconnectSaved;
  int tests = 0;
  bool rejectSave = false;
  List<String> issues = const [];
  @override
  Future<String> testMysqlConnection(SyncMysqlTarget target) async {
    tests++;
    testedTarget = target;
    return '连接和主库身份检查通过。';
  }

  @override
  Future<List<String>> inspectStandaloneTarget(String sqlitePath) async =>
      issues;

  @override
  Future<void> selectStandalone(String sqlitePath) async {
    savedStandalone = sqlitePath;
  }

  @override
  Future<void> selectMysql({
    required SyncMysqlTarget target,
    required String dataDirectory,
    required String standalonePath,
    int? reconnectSeconds,
  }) async {
    if (rejectSave) {
      throw SyncProtocolException('identity_mismatch', '目标副本身份异常，原副本已保留');
    }
    savedTarget = target;
  }

  @override
  Future<void> setReconnectInterval(int seconds) async {
    reconnectSaved = seconds;
  }
}

Widget _page(_Configuration service, {SyncMysqlTarget? initial}) => MaterialApp(
  home: SyncConfigurationPage(
    service: service,
    dataDirectory: 'unused',
    standalonePath: '',
    initialMysql: initial,
  ),
);

Future<void> _tap(WidgetTester tester, String text) async {
  final f = find.text(text).first;
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
  // 等提示消失，避免遮挡下一次点击。
  await tester.pump(const Duration(seconds: 6));
  await tester.pumpAndSettle();
}

Future<void> _press(WidgetTester tester, String text) async {
  tester
      .widget<OutlinedButton>(find.widgetWithText(OutlinedButton, text))
      .onPressed!();
  await tester.pumpAndSettle();
}

FilledButton _saveButton(WidgetTester tester) =>
    tester.widget<FilledButton>(find.widgetWithText(FilledButton, '保存配置'));

void main() {
  test('离线重连周期与 Windows 一致', () {
    expect(defaultReconnectIntervalSeconds, 30);
    expect(reconnectIntervalSeconds, {15, 30, 60});
  });

  test('端口校验共用', () {
    expect(parseSyncPort(' 3307 '), 3307);
    for (final bad in ['', '0', '65536', 'abc']) {
      expect(() => parseSyncPort(bad), throwsA(isA<SyncProtocolException>()));
    }
  });

  testWidgets('首次配置：须先测试，改动后测试失效，localhost 不改写', (tester) async {
    final service = _Configuration();
    await tester.pumpWidget(
      _page(
        service,
        initial: SyncMysqlTarget(
          host: 'localhost',
          port: 3306,
          database: 'clinic',
          user: 'database-user',
          password: 'legacy',
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('应用登录用户名'), findsNothing);
    expect(find.text('legacy'), findsNothing);
    expect(_saveButton(tester).onPressed, isNull);
    await _tap(tester, '测试连接');
    expect(service.testedTarget?.host, 'localhost');
    expect(service.testedTarget?.password, 'legacy');
    expect(_saveButton(tester).onPressed, isNotNull);
    final db = find.byKey(const ValueKey('sync-field-数据库名'));
    await tester.ensureVisible(db);
    await tester.enterText(db, 'other');
    await tester.pump();
    expect(find.text('有未保存修改'), findsOneWidget);
    expect(_saveButton(tester).onPressed, isNull);
    await _press(tester, '测试连接');
    expect(service.tests, 2);
    _saveButton(tester).onPressed!();
    await tester.pumpAndSettle();
    expect(service.savedTarget?.database, 'other');
    expect(service.savedTarget?.host, 'localhost');
    expect(find.textContaining('需要完整重启后生效'), findsOneWidget);
    expect(find.text('编辑'), findsWidgets);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('已保存：锁定只读，编辑时密码留空沿用已保存密码', (tester) async {
    final service = _Configuration(_saved);
    await tester.pumpWidget(_page(service));
    await tester.pumpAndSettle();
    expect(find.text('已保存 ••••••'), findsOneWidget);
    expect(find.text('已保存'), findsNothing);
    expect(find.byType(TextField), findsNothing);
    await _tap(tester, '编辑');
    expect(find.text('stored-secret'), findsNothing);
    await _tap(tester, '测试连接');
    await _tap(tester, '保存配置');
    expect(service.savedTarget?.password, 'stored-secret');
  });

  testWidgets('保存身份检查失败明确提示并保留编辑，重试成功后退出编辑', (tester) async {
    final service = _Configuration(_saved)..rejectSave = true;
    await tester.pumpWidget(_page(service));
    await tester.pumpAndSettle();
    await _tap(tester, '编辑');
    await _tap(tester, '测试连接');
    _saveButton(tester).onPressed!();
    await tester.pumpAndSettle();
    expect(find.text('保存失败：目标副本身份异常，原副本已保留'), findsOneWidget);
    expect(find.byType(TextField), findsWidgets);
    service.rejectSave = false;
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    await _tap(tester, '保存配置');
    expect(find.byType(TextField), findsNothing);
    expect(find.textContaining('需要完整重启后生效'), findsOneWidget);
  });

  testWidgets('独立库文件身份验证通过即可保存，不声称完整结构匹配', (tester) async {
    final service = _Configuration(_saved);
    await tester.pumpWidget(_page(service));
    await tester.pumpAndSettle();
    await _tap(tester, '编辑');
    await _tap(tester, '独立 SQLite');
    await tester.enterText(
      find.byKey(const ValueKey('sync-field-独立 SQLite 文件路径')),
      'fixture.sqlite',
    );
    await _press(tester, '测试连接');
    expect(find.textContaining('文件与库身份检查通过'), findsOneWidget);
    await _tap(tester, '保存配置');
    expect(service.savedStandalone, 'fixture.sqlite');
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('大量检查问题只显示简要错误，详情限高展开', (tester) async {
    final service = _Configuration(_saved)
      ..issues = List.generate(80, (i) => '缺少必需字段 table.field_$i');
    await tester.pumpWidget(_page(service));
    await tester.pumpAndSettle();
    await _tap(tester, '编辑');
    await _tap(tester, '独立 SQLite');
    await tester.enterText(
      find.byKey(const ValueKey('sync-field-独立 SQLite 文件路径')),
      'fixture.sqlite',
    );
    await _press(tester, '测试连接');
    expect(find.text('测试失败：发现 80 项阻断问题，请查看连接检查详情'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('connection-test-details')),
      findsOneWidget,
    );
    expect(_saveButton(tester).onPressed, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('SQLite 字段只在 SQLite 模式显示', (tester) async {
    await tester.pumpWidget(_page(_Configuration()));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('sync-field-独立 SQLite 文件路径')),
      findsNothing,
    );
    await _tap(tester, '独立 SQLite');
    expect(
      find.byKey(const ValueKey('sync-field-独立 SQLite 文件路径')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('sync-field-主机地址')), findsNothing);
  });

  testWidgets('断线重连选择后独立保存，不写入连接配置', (tester) async {
    final service = _Configuration(_saved);
    await tester.pumpWidget(_page(service));
    await tester.pumpAndSettle();
    expect(find.text('从主库重新下载完整副本'), findsNothing);
    final control = find.byType(DropdownButton<int>);
    expect(tester.widget<DropdownButton<int>>(control).value, 30);
    tester.widget<DropdownButton<int>>(control).onChanged?.call(15);
    await tester.pumpAndSettle();
    expect(service.reconnectSaved, 15);
    expect(service.savedTarget, isNull);
    expect(tester.widget<DropdownButton<int>>(control).value, 15);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('有未保存修改时离开需确认', (tester) async {
    final service = _Configuration(_saved);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder:
              (context) => TextButton(
                onPressed:
                    () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder:
                            (_) => SyncConfigurationPage(
                              service: service,
                              dataDirectory: 'unused',
                              standalonePath: '',
                            ),
                      ),
                    ),
                child: const Text('open'),
              ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await _tap(tester, '编辑');
    await tester.enterText(find.byKey(const ValueKey('sync-field-数据库名')), 'x');
    await tester.pump();
    final nav = tester.state<NavigatorState>(find.byType(Navigator));
    nav.maybePop();
    await tester.pumpAndSettle();
    expect(find.text('放弃修改？'), findsOneWidget);
  });

  test('configurationWarning 可读', () {
    expect(
      SyncSessionFactory.configurationWarning,
      anyOf(isNull, isA<String>()),
    );
  });
}

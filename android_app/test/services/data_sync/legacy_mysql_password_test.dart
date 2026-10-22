import 'package:dentist_app/models/database_config.dart';
import 'package:dentist_app/services/data_sync/sync_credentials.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, Object?> _profile({String host = '192.0.2.10'}) => {
  'selected_source': 'mysql_primary',
  'mysql': {
    'host': host,
    'port': 3306,
    'database': 'clinic',
    'user': 'u',
    'password_ref': 'mysql_primary_v2',
  },
};

MySqlConfig _legacy(String password) => MySqlConfig(
  host: '192.0.2.10',
  port: '3306',
  database: 'clinic',
  username: 'u',
  password: password,
);

void main() {
  test('安全存储有密码时优先使用，不读旧明文', () async {
    final result = await resolveLegacyMysqlPassword(
      _legacy('old-plain'),
      readSecure: (_) async => 'new-secure',
      writeSecure: (_, _) async => fail('不应写入'),
      readProfile: () async => _profile(),
    );
    expect(result, 'new-secure');
  });

  test('安全存储为空时迁移一次旧明文', () async {
    final secure = <String, String>{};
    Future<String> run() => resolveLegacyMysqlPassword(
      _legacy('old-plain'),
      readSecure: (k) async => secure[k],
      writeSecure: (k, v) async => secure[k] = v,
      readProfile: () async => _profile(),
    );
    expect(await run(), 'old-plain');
    expect(secure['mysql_primary_v2'], 'old-plain');
    secure['mysql_primary_v2'] = 'changed-in-new-page';
    expect(await run(), 'changed-in-new-page');
  });

  test('主库与旧连接不一致或无新配置时沿用旧密码', () async {
    for (final profile in [null, _profile(host: '198.51.100.1')]) {
      final result = await resolveLegacyMysqlPassword(
        _legacy('old-plain'),
        readSecure: (_) async => 'new-secure',
        writeSecure: (_, _) async => fail('不应写入'),
        readProfile: () async => profile,
      );
      expect(result, 'old-plain');
    }
  });

  test('两处都没有密码时返回空且不写入', () async {
    final result = await resolveLegacyMysqlPassword(
      _legacy(''),
      readSecure: (_) async => null,
      writeSecure: (_, _) async => fail('不应写入'),
      readProfile: () async => _profile(),
    );
    expect(result, '');
  });
}

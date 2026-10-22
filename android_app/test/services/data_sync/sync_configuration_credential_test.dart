import 'package:dentist_app/services/data_sync/sync_configuration.dart';
import 'package:dentist_app/services/data_sync/sync_protocol.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('首次保存主库时，缺少旧凭据不中断回滚读取', () async {
    final value = await previousCredentialOrEmpty((_) async {
      throw SyncProtocolException('not_ready', '同步凭据缺少对应的主库配置');
    });

    expect(value, isEmpty);
  });

  test('旧凭据存在时原样返回，其他协议错误继续抛出', () async {
    expect(await previousCredentialOrEmpty((_) async => 'secret'), 'secret');
    expect(
      () => previousCredentialOrEmpty((_) async {
        throw SyncProtocolException('validation', '凭据损坏');
      }),
      throwsA(
        isA<SyncProtocolException>().having(
          (error) => error.code,
          'code',
          'validation',
        ),
      ),
    );
  });
}

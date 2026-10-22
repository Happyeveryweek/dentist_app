import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'ai_key_cipher.dart';

const aiAccountEncryptionVersion = 2;
// 保留既有表结构，固定槽位代表账号配置；device_id 不再限制读取设备。
const aiAccountSettingsSlot = '00000000000000000000000000000000';

/// 仅在认证成功后绑定；不保存登录密码或把解密材料写入业务数据库。
class AiAccountKeys {
  static final instance = AiAccountKeys();

  String? _scope;
  Uint8List? _key;
  String? _passwordRevision;

  static Future<Uint8List> derive(
    String databaseUuid,
    int userId,
    String password,
  ) => Isolate.run(() {
    // 随机主库 UUID 隔离不同数据库；用途前缀避免与登录密码校验值复用。
    final salt = utf8.encode('ai-account-key-v2:$databaseUuid:$userId');
    final hmac = Hmac(sha256, utf8.encode(password));
    var block = hmac.convert([...salt, 0, 0, 0, 1]).bytes;
    final result = Uint8List.fromList(block);
    const iterations = 210000;
    for (var iteration = 1; iteration < iterations; iteration++) {
      block = hmac.convert(block).bytes;
      for (var i = 0; i < result.length; i++) {
        result[i] ^= block[i];
      }
    }
    return result;
  });

  Future<void> unlock(
    String databaseUuid,
    int userId,
    String password, {
    String? passwordVerifier,
  }) async {
    bind(
      databaseUuid,
      userId,
      await derive(databaseUuid, userId, password),
      passwordVerifier: passwordVerifier,
    );
  }

  void bind(
    String databaseUuid,
    int userId,
    Uint8List key, {
    String? passwordVerifier,
  }) {
    clear();
    _scope = '$databaseUuid:$userId';
    _key = Uint8List.fromList(key);
    _passwordRevision =
        passwordVerifier == null
            ? null
            : sha256.convert(utf8.encode(passwordVerifier)).toString();
  }

  AiKeyCipher cipherFor(
    String databaseUuid,
    int userId, {
    String? passwordVerifier,
  }) {
    final key = _key;
    if (_scope != '$databaseUuid:$userId' || key == null) {
      throw AiKeyException('请重新登录当前账号，以解锁 AI 配置。');
    }
    if (_passwordRevision != null &&
        (passwordVerifier == null ||
            sha256.convert(utf8.encode(passwordVerifier)).toString() !=
                _passwordRevision)) {
      throw AiKeyException('账号密码已变更，请重新登录后使用 AI 配置。');
    }
    return AiKeyCipher(MemoryDeviceKeyStore()..value = Uint8List.fromList(key));
  }

  void clear() {
    _key?.fillRange(0, _key?.length ?? 0, 0);
    _key = null;
    _scope = null;
    _passwordRevision = null;
  }
}

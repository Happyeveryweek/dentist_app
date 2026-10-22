import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:encrypt/encrypt.dart' as encrypt;

const aiDeviceKeyStorageKey = 'ai_provider_device_key_v1';
const aiEncryptionVersion = 1;

class AiKeySeal {
  const AiKeySeal({
    required this.ciphertext,
    required this.nonce,
    required this.hint,
  });

  final String ciphertext;
  final String nonce;
  final String? hint;
}

abstract class DeviceKeyStore {
  Future<Uint8List?> read();
  Future<void> write(Uint8List key);
}

class MemoryDeviceKeyStore implements DeviceKeyStore {
  Uint8List? value;

  @override
  Future<Uint8List?> read() async => value;

  @override
  Future<void> write(Uint8List key) async {
    value = Uint8List.fromList(key);
  }
}

class AiKeyCipher {
  AiKeyCipher(this.store, {Random? random})
    : _random = random ?? Random.secure();

  final DeviceKeyStore store;
  final Random _random;

  Future<AiKeySeal> seal(String apiKey) async {
    final key = await _key();
    final nonce = _bytes(12);
    final encrypted = _encrypter(key).encrypt(apiKey, iv: encrypt.IV(nonce));
    return AiKeySeal(
      ciphertext: base64Encode(encrypted.bytes),
      nonce: base64Encode(nonce),
      hint: apiKey.length >= 8 ? apiKey.substring(apiKey.length - 4) : null,
    );
  }

  Future<String> open(AiKeySeal seal) async {
    final stored = await store.read();
    if (stored == null || stored.length != 32) {
      throw AiKeyException('这台设备没有解密密钥，请重新输入 API Key。');
    }
    try {
      final nonce = base64Decode(seal.nonce);
      if (nonce.length != 12) {
        throw AiKeyException('密钥数据不完整，请重新输入 API Key。');
      }
      return _encrypter(stored).decrypt(
        encrypt.Encrypted(base64Decode(seal.ciphertext)),
        iv: encrypt.IV(Uint8List.fromList(nonce)),
      );
    } on AiKeyException {
      rethrow;
    } catch (_) {
      throw AiKeyException('这台设备无法解密已保存的 API Key，请重新输入。');
    }
  }

  Future<Uint8List> _key() async {
    final existing = await store.read();
    if (existing != null && existing.length == 32) return existing;
    final created = _bytes(32);
    await store.write(created);
    return created;
  }

  Uint8List _bytes(int length) {
    final bytes = Uint8List(length);
    for (var i = 0; i < length; i++) {
      bytes[i] = _random.nextInt(256);
    }
    return bytes;
  }

  encrypt.Encrypter _encrypter(Uint8List key) {
    return encrypt.Encrypter(
      encrypt.AES(encrypt.Key(key), mode: encrypt.AESMode.gcm),
    );
  }
}

class AiKeyException implements Exception {
  AiKeyException(this.message);

  final String message;

  @override
  String toString() => message;
}

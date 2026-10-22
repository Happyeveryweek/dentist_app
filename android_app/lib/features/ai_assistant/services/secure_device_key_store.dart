import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'ai_key_cipher.dart';

class SecureDeviceKeyStore implements DeviceKeyStore {
  const SecureDeviceKeyStore();

  static const FlutterSecureStorage _storage = FlutterSecureStorage();

  @override
  Future<Uint8List?> read() async {
    final raw = await _storage.read(key: aiDeviceKeyStorageKey);
    if (raw == null || raw.isEmpty) return null;
    return Uint8List.fromList(base64Decode(raw));
  }

  @override
  Future<void> write(Uint8List key) async {
    await _storage.write(key: aiDeviceKeyStorageKey, value: base64Encode(key));
  }
}

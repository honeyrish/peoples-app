import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/services.dart';

import 'backup.dart';

/// Password-protected backups: the JSON from `encodeBackup` is encrypted with
/// AES-256-GCM under a key derived from the password (PBKDF2-HMAC-SHA256,
/// random salt). GCM also detects a wrong password or a tampered file.
///
/// The file is still JSON, so the app can tell encrypted and plain backups
/// apart; only the header (algorithms, salt, nonce) is readable.
class BackupCrypto {
  static const marker = 'peoples_app_encrypted';
  static const version = 1;

  /// OWASP's 2023 recommendation for PBKDF2-HMAC-SHA256.
  static const defaultIterations = 600000;

  /// Refuse absurd values from a file (a tiny count would make the password
  /// easy to guess; a huge one would hang the app).
  static const minIterations = 100000;
  static const maxIterations = 5000000;

  static const minPasswordLength = 8;

  /// Binds the ciphertext to this format, so it can't be reused elsewhere.
  static final _aad = utf8.encode('$marker/v$version');

  static const _channel = MethodChannel('peoples_app/crypto');

  /// Derive keys with Android's built-in PBKDF2 (MainActivity), which is much
  /// faster than pure Dart. Tests turn this off (there is no Android host).
  static bool useNative = Platform.isAndroid;

  static bool isEncrypted(String text) {
    try {
      final root = jsonDecode(text);
      return root is Map && root['app'] == marker;
    } on FormatException {
      return false;
    }
  }

  /// Encrypts [plainJson]. Key derivation takes a moment by design; it runs
  /// natively on Android and in a background isolate elsewhere, so the UI
  /// stays responsive.
  static Future<String> encrypt(String plainJson, String password,
      {int iterations = defaultIterations}) async {
    final salt = SecretKeyData.random(length: 16).bytes;
    final key = await _deriveKeyBytes(password, salt, iterations);
    return Isolate.run(() => _encrypt(plainJson, key, salt, iterations));
  }

  /// Decrypts an encrypted backup. Throws [BackupException] for a wrong
  /// password, a damaged file or an unsupported format.
  static Future<String> decrypt(String encryptedJson, String password) async {
    final header = _parse(encryptedJson);
    final key = await _deriveKeyBytes(password, header.salt, header.iterations);
    return Isolate.run(() => _decrypt(header, key));
  }

  static Future<List<int>> _deriveKeyBytes(String password, List<int> salt, int iterations) async {
    if (useNative) {
      final key = await _channel.invokeMethod<Uint8List>('pbkdf2', {
        'password': password,
        'salt': Uint8List.fromList(salt),
        'iterations': iterations,
      });
      if (key != null && key.length == 32) return key;
    }
    return Isolate.run(() async {
      final k = await Pbkdf2(macAlgorithm: Hmac.sha256(), iterations: iterations, bits: 256)
          .deriveKeyFromPassword(password: password, nonce: salt);
      return k.extractBytes();
    });
  }

  static Future<String> _encrypt(
      String plainJson, List<int> keyBytes, List<int> salt, int iterations) async {
    final aes = AesGcm.with256bits();
    final box = await aes.encrypt(utf8.encode(plainJson),
        secretKey: SecretKeyData(keyBytes), nonce: aes.newNonce(), aad: _aad);
    return const JsonEncoder.withIndent(' ').convert({
      'app': marker,
      'format': version,
      'kdf': {'name': 'pbkdf2-hmac-sha256', 'iterations': iterations, 'salt': base64.encode(salt)},
      'cipher': {'name': 'aes-256-gcm', 'nonce': base64.encode(box.nonce)},
      'data': base64.encode([...box.cipherText, ...box.mac.bytes]),
    });
  }

  static _Header _parse(String encryptedJson) {
    final int iterations;
    final List<int> salt, nonce, data;
    try {
      final root = jsonDecode(encryptedJson) as Map;
      if (root['app'] != marker) throw BackupException('This is not an encrypted backup.');
      final format = root['format'];
      if (format is! int || format > version) {
        throw BackupException(
            'This backup was made by a newer version of the app. Update the app first.');
      }
      final kdf = root['kdf'] as Map;
      final cipher = root['cipher'] as Map;
      if (kdf['name'] != 'pbkdf2-hmac-sha256' || cipher['name'] != 'aes-256-gcm') {
        throw BackupException('This backup uses an unsupported encryption method.');
      }
      iterations = kdf['iterations'] as int;
      salt = base64.decode(kdf['salt'] as String);
      nonce = base64.decode(cipher['nonce'] as String);
      data = base64.decode(root['data'] as String);
    } on BackupException {
      rethrow;
    } catch (_) {
      throw BackupException('This encrypted backup is damaged.');
    }
    if (iterations < minIterations || iterations > maxIterations ||
        salt.length < 16 || nonce.length != 12 || data.length < 16) {
      throw BackupException('This encrypted backup is damaged.');
    }
    return _Header(iterations, salt, nonce, data);
  }

  static Future<String> _decrypt(_Header h, List<int> keyBytes) async {
    final box = SecretBox(h.data.sublist(0, h.data.length - 16),
        nonce: h.nonce, mac: Mac(h.data.sublist(h.data.length - 16)));
    try {
      final plain =
          await AesGcm.with256bits().decrypt(box, secretKey: SecretKeyData(keyBytes), aad: _aad);
      return utf8.decode(plain);
    } on SecretBoxAuthenticationError {
      throw BackupException('Wrong password, or the file has been changed.');
    } on FormatException {
      throw BackupException('This encrypted backup is damaged.');
    }
  }
}

class _Header {
  final int iterations;
  final List<int> salt, nonce, data;
  const _Header(this.iterations, this.salt, this.nonce, this.data);
}

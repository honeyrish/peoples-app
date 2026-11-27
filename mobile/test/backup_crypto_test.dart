import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:peoples_app/services/backup.dart';
import 'package:peoples_app/services/backup_crypto.dart';

void main() {
  BackupCrypto.useNative = false; // no Android host in unit tests
  const plain = '{"app":"peoples_app","format":1,"tables":{"person":[{"name":"Priya"}]}}';
  // Minimum allowed count keeps the tests fast; the app uses the default.
  const it = BackupCrypto.minIterations;

  test('round-trips and hides the content', () async {
    final enc = await BackupCrypto.encrypt(plain, 'correct horse', iterations: it);
    expect(enc, isNot(contains('Priya')));
    expect(BackupCrypto.isEncrypted(enc), isTrue);
    expect(BackupCrypto.isEncrypted(plain), isFalse);
    expect(BackupCrypto.isEncrypted('not json'), isFalse);
    expect(await BackupCrypto.decrypt(enc, 'correct horse'), plain);
  });

  test('same password gives a different file each time', () async {
    final a = await BackupCrypto.encrypt(plain, 'correct horse', iterations: it);
    final b = await BackupCrypto.encrypt(plain, 'correct horse', iterations: it);
    expect(a, isNot(b));
  });

  test('wrong password and tampering are rejected', () async {
    final enc = await BackupCrypto.encrypt(plain, 'correct horse', iterations: it);
    await expectLater(BackupCrypto.decrypt(enc, 'wrong horse'),
        throwsA(isA<BackupException>().having((e) => e.message, 'message', contains('Wrong password'))));

    final root = jsonDecode(enc) as Map<String, dynamic>;
    final data = base64.decode(root['data'] as String);
    data[0] ^= 1;
    root['data'] = base64.encode(data);
    await expectLater(BackupCrypto.decrypt(jsonEncode(root), 'correct horse'),
        throwsA(isA<BackupException>()));
  });

  test('damaged or weakened headers are rejected', () async {
    final enc = jsonDecode(await BackupCrypto.encrypt(plain, 'pw123456', iterations: it))
        as Map<String, dynamic>;
    final weak = {...enc, 'kdf': {...enc['kdf'] as Map, 'iterations': 1000}};
    await expectLater(BackupCrypto.decrypt(jsonEncode(weak), 'pw123456'),
        throwsA(isA<BackupException>().having((e) => e.message, 'message', contains('damaged'))));
    final newer = {...enc, 'format': 99};
    await expectLater(BackupCrypto.decrypt(jsonEncode(newer), 'pw123456'),
        throwsA(isA<BackupException>().having((e) => e.message, 'message', contains('newer'))));
    await expectLater(BackupCrypto.decrypt('{"app":"peoples_app_encrypted"}', 'pw123456'),
        throwsA(isA<BackupException>()));
  });

  test('default strength takes a bearable time', () async {
    final sw = Stopwatch()..start();
    await BackupCrypto.encrypt(plain, 'correct horse');
    // Logged so the cost is visible; debug-mode Dart is much slower than release.
    // ignore: avoid_print
    print('PBKDF2 ${BackupCrypto.defaultIterations} iterations: ${sw.elapsedMilliseconds} ms');
  }, timeout: const Timeout(Duration(minutes: 2)));
}

import 'package:flutter_test/flutter_test.dart';
import 'package:peoples_app/services/app_lock.dart';
import 'package:peoples_app/services/backup.dart';

void main() {
  final t0 = DateTime(2026, 11, 27, 10);
  bool lockAfter(Duration away, {int grace = 60, bool enabled = true}) =>
      AutoLockPolicy.shouldLock(
        enabled: enabled,
        backgroundedAt: t0,
        now: t0.add(away),
        grace: Duration(seconds: grace),
      );

  test('locks only after the grace period', () {
    expect(lockAfter(const Duration(seconds: 59)), isFalse);
    expect(lockAfter(const Duration(seconds: 60)), isTrue);
    expect(lockAfter(const Duration(hours: 3)), isTrue);
  });

  test('"Immediately" locks after any time away', () {
    expect(lockAfter(Duration.zero, grace: 0), isTrue);
  });

  test('never locks when disabled or not backgrounded', () {
    expect(lockAfter(const Duration(hours: 1), enabled: false), isFalse);
    expect(
        AutoLockPolicy.shouldLock(
            enabled: true, backgroundedAt: null, now: t0, grace: Duration.zero),
        isFalse);
  });

  test('app lock settings never go into a backup', () {
    final text = encodeBackup({
      'app_setting': [
        {'key': 'app_lock_enabled', 'value': 'true'},
        {'key': 'app_lock_grace_seconds', 'value': '0'},
        {'key': 'reminder_minutes', 'value': '540'},
      ],
    }, t0);
    expect(decodeBackup(text).tables['app_setting']!.map((r) => r['key']), ['reminder_minutes']);
  });
}

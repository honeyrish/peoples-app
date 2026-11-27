import 'dart:io';

import 'package:flutter/services.dart';

import '../data/repositories.dart';
import '../models/person.dart';

/// Notices phone calls with people in the app (Android, opt-in, read-only).
/// Matching happens on the phone; numbers are never uploaded.

class CallRecord {
  final String number;
  final DateTime when;
  final Duration duration;
  const CallRecord(this.number, this.when, this.duration);
}

class MatchedCall {
  final Person person;
  final DateTime when;
  final Duration duration;
  const MatchedCall(this.person, this.when, this.duration);
}

/// Last 10 digits, so "+91 98765-43210" and "098765 43210" match.
String? phoneKey(String? number) {
  if (number == null) return null;
  final digits = number.replaceAll(RegExp(r'\D'), '');
  if (digits.length < 7) return null;
  return digits.length > 10 ? digits.substring(digits.length - 10) : digits;
}

/// Calls (at least [minDuration] long, i.e. actually answered) with people in
/// [people], newest first, one per person.
List<MatchedCall> matchCalls(List<CallRecord> calls, List<Person> people,
    {Duration minDuration = const Duration(seconds: 20)}) {
  final byKey = <String, Person>{
    for (final p in people)
      if (phoneKey(p.phone) != null) phoneKey(p.phone)!: p,
  };
  final seen = <int>{};
  final out = <MatchedCall>[];
  final sorted = [...calls]..sort((a, b) => b.when.compareTo(a.when));
  for (final c in sorted) {
    if (c.duration < minDuration) continue;
    final p = byKey[phoneKey(c.number)];
    if (p == null || !seen.add(p.id!)) continue;
    out.add(MatchedCall(p, c.when, c.duration));
  }
  return out;
}

class CallHistory {
  static const _channel = MethodChannel('peoples_app/calls');
  static const _enabledKey = 'call_history_enabled';
  static const _autoKey = 'call_history_auto_contacted';

  static bool get supported => Platform.isAndroid;

  static Future<bool> enabled() async =>
      supported && (await const SettingsRepository().get(_enabledKey)) == 'true';

  static Future<bool> autoMarkContacted() async =>
      (await const SettingsRepository().get(_autoKey)) != 'false';

  static Future<void> setAutoMarkContacted(bool on) =>
      const SettingsRepository().set(_autoKey, on.toString());

  /// Turns the feature on (asking for the permission) or off.
  static Future<bool> setEnabled(bool on) async {
    if (on) {
      final granted = await _channel.invokeMethod<bool>('requestPermission') ?? false;
      if (!granted) return false;
    }
    await const SettingsRepository().set(_enabledKey, on.toString());
    return true;
  }

  /// Calls with your people in the last [days] days. Empty when off or not
  /// permitted.
  static Future<List<MatchedCall>> recent({int days = 3}) async {
    if (!await enabled()) return const [];
    try {
      if (await _channel.invokeMethod<bool>('hasPermission') != true) return const [];
      final since = DateTime.now().subtract(Duration(days: days));
      final raw = await _channel.invokeListMethod<Map<Object?, Object?>>(
              'recentCalls', {'sinceMs': since.millisecondsSinceEpoch}) ??
          const [];
      final calls = [
        for (final r in raw)
          CallRecord(
            (r['number'] as String?) ?? '',
            DateTime.fromMillisecondsSinceEpoch((r['date'] as num).toInt()),
            Duration(seconds: (r['duration'] as num).toInt()),
          ),
      ];
      return matchCalls(calls, await const PeopleRepository().list());
    } on PlatformException {
      return const [];
    }
  }

  /// Marks people as contacted for calls newer than their last contact (when
  /// that option is on). Returns how many were updated.
  static Future<int> syncContacted() async {
    if (!await enabled() || !await autoMarkContacted()) return 0;
    var n = 0;
    for (final c in await recent(days: 7)) {
      final last = c.person.lastContactedAt;
      if (last == null || c.when.isAfter(last)) {
        await const PeopleRepository().markContacted(c.person, c.when, note: 'Phone call');
        n++;
      }
    }
    return n;
  }
}

import 'package:flutter_test/flutter_test.dart';
import 'package:peoples_app/models/person.dart';
import 'package:peoples_app/services/call_history.dart';

void main() {
  final t = DateTime(2026, 11, 28, 10);
  Person p(int id, String? phone) =>
      Person(id: id, name: 'P$id', phone: phone, createdAt: t, updatedAt: t);

  test('phone numbers match on their last 10 digits', () {
    expect(phoneKey('+91 98765-43210'), '9876543210');
    expect(phoneKey('098765 43210'), '9876543210');
    expect(phoneKey('12345'), isNull);
    expect(phoneKey(null), isNull);
  });

  test('answered calls are matched to people, newest first, once each', () {
    final calls = [
      CallRecord('+919876543210', t.subtract(const Duration(hours: 5)), const Duration(minutes: 3)),
      CallRecord('9876543210', t.subtract(const Duration(hours: 1)), const Duration(minutes: 12)),
      CallRecord('+911111111111', t, const Duration(minutes: 2)), // not a person in the app
      CallRecord('98111 22233', t, const Duration(seconds: 5)), // missed / too short
    ];
    final matched = matchCalls(calls, [p(1, '+91 98765 43210'), p(2, '9811122233'), p(3, null)]);
    expect(matched.length, 1);
    expect(matched.single.person.id, 1);
    expect(matched.single.duration, const Duration(minutes: 12));
  });
}

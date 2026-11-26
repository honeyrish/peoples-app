import 'dart:convert';

const personCategories = [
  'Friend',
  'Family',
  'Classmate',
  'Colleague',
  'Mentor',
  'Other',
];

class Person {
  final int? id;
  final String name;
  final String? phone;
  final String? email;
  final String? category;
  final String? profileImagePath;
  final String? howMet;
  final String? notes;
  final int? contactFrequencyDays;

  /// ISO weekdays (1 = Monday … 7 = Sunday).
  final List<int> preferredDays;

  /// "HH:mm", 24-hour.
  final String? preferredTime;
  final DateTime? lastContactedAt;
  final DateTime? nextFollowUpAt;
  final DateTime createdAt;
  final DateTime updatedAt;

  const Person({
    this.id,
    required this.name,
    this.phone,
    this.email,
    this.category,
    this.profileImagePath,
    this.howMet,
    this.notes,
    this.contactFrequencyDays,
    this.preferredDays = const [],
    this.preferredTime,
    this.lastContactedAt,
    this.nextFollowUpAt,
    required this.createdAt,
    required this.updatedAt,
  });

  String get initials {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty);
    return parts.take(2).map((p) => p[0].toUpperCase()).join();
  }

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'name': name,
        'phone': phone,
        'email': email,
        'category': category,
        'profile_image_path': profileImagePath,
        'how_met': howMet,
        'notes': notes,
        'contact_frequency_days': contactFrequencyDays,
        'preferred_days': jsonEncode(preferredDays),
        'preferred_time': preferredTime,
        'last_contacted_at': lastContactedAt?.toIso8601String(),
        'next_follow_up_at': nextFollowUpAt?.toIso8601String(),
        'created_at': createdAt.toIso8601String(),
        'updated_at': updatedAt.toIso8601String(),
      };

  factory Person.fromMap(Map<String, Object?> m) => Person(
        id: m['id'] as int?,
        name: m['name'] as String,
        phone: m['phone'] as String?,
        email: m['email'] as String?,
        category: m['category'] as String?,
        profileImagePath: m['profile_image_path'] as String?,
        howMet: m['how_met'] as String?,
        notes: m['notes'] as String?,
        contactFrequencyDays: m['contact_frequency_days'] as int?,
        preferredDays: _decodeDays(m['preferred_days'] as String?),
        preferredTime: m['preferred_time'] as String?,
        lastContactedAt: parseDate(m['last_contacted_at']),
        nextFollowUpAt: parseDate(m['next_follow_up_at']),
        createdAt: DateTime.parse(m['created_at'] as String),
        updatedAt: DateTime.parse(m['updated_at'] as String),
      );

  Person copyWith({
    String? name,
    String? phone,
    String? email,
    String? category,
    String? howMet,
    String? notes,
    int? contactFrequencyDays,
    List<int>? preferredDays,
    String? preferredTime,
    DateTime? lastContactedAt,
    DateTime? nextFollowUpAt,
    bool clearNextFollowUp = false,
    DateTime? updatedAt,
  }) =>
      Person(
        id: id,
        name: name ?? this.name,
        phone: phone ?? this.phone,
        email: email ?? this.email,
        category: category ?? this.category,
        profileImagePath: profileImagePath,
        howMet: howMet ?? this.howMet,
        notes: notes ?? this.notes,
        contactFrequencyDays: contactFrequencyDays ?? this.contactFrequencyDays,
        preferredDays: preferredDays ?? this.preferredDays,
        preferredTime: preferredTime ?? this.preferredTime,
        lastContactedAt: lastContactedAt ?? this.lastContactedAt,
        nextFollowUpAt:
            clearNextFollowUp ? null : (nextFollowUpAt ?? this.nextFollowUpAt),
        createdAt: createdAt,
        updatedAt: updatedAt ?? DateTime.now(),
      );

  static List<int> _decodeDays(String? raw) {
    if (raw == null || raw.isEmpty) return const [];
    try {
      return (jsonDecode(raw) as List).cast<int>();
    } catch (_) {
      return const [];
    }
  }
}

DateTime? parseDate(Object? value) =>
    value is String && value.isNotEmpty ? DateTime.tryParse(value) : null;

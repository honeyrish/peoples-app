import '../data/repositories.dart';

/// The last few people you wrote notes about, so pickers list them first.
class RecentPeople {
  static const _key = 'recent_people';
  static const _max = 3;

  static Future<List<int>> ids() async {
    final raw = await const SettingsRepository().get(_key);
    if (raw == null || raw.isEmpty) return const [];
    return [for (final p in raw.split(',')) ?int.tryParse(p)];
  }

  static Future<void> remember(int personId) async {
    final list = [personId, ...(await ids()).where((id) => id != personId)].take(_max);
    await const SettingsRepository().set(_key, list.join(','));
  }
}

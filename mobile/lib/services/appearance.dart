import 'package:material_ui/material_ui.dart';

import '../data/repositories.dart';

/// Theme mode and accent colour, saved in settings and applied app-wide.
class Appearance {
  static const accents = <String, Color>{
    'Ocean': Color(0xFF3F6E8C),
    'Forest': Color(0xFF3B7D4F),
    'Sunset': Color(0xFFC0582B),
    'Grape': Color(0xFF6B4FA0),
    'Rose': Color(0xFFB4406A),
  };

  static final notifier = ValueNotifier<(ThemeMode, String)>((ThemeMode.system, 'Ocean'));

  static const _modeKey = 'theme_mode';
  static const _accentKey = 'accent';

  static Future<void> load() async {
    const repo = SettingsRepository();
    final mode = switch (await repo.get(_modeKey)) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
    final accent = await repo.get(_accentKey);
    notifier.value = (mode, accents.containsKey(accent) ? accent! : 'Ocean');
  }

  static Future<void> setMode(ThemeMode mode) async {
    await const SettingsRepository().set(_modeKey, mode.name);
    notifier.value = (mode, notifier.value.$2);
  }

  static Future<void> setAccent(String accent) async {
    await const SettingsRepository().set(_accentKey, accent);
    notifier.value = (notifier.value.$1, accent);
  }
}

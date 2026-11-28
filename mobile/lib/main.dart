import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'data/database.dart';
import 'data/repositories.dart';
import 'services/ai_api.dart';
import 'services/app_lock.dart';
import 'services/call_history.dart';
import 'services/appearance.dart';
import 'services/notifications.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Draw behind transparent system bars on every Android version (Android 9
  // and older otherwise tint the status bar and paint a black navigation bar).
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Color(0x00000000),
    systemNavigationBarColor: Color(0x00000000),
    systemNavigationBarContrastEnforced: false,
  ));
  await AppDatabase.instance.db; // open + migrate before first frame
  await const SettingsRepository().loadPrefs();

  final notifications = NotificationService.instance;
  notifications.onResponse = handleNotificationResponse;
  await notifications.init();
  await Appearance.load();
  await AppLock.instance.init(); // locks at startup when enabled

  runApp(const PeoplesApp());
  AiApi().warmUp(); // a hosted backend may be asleep; wake it in the background
  CallHistory.syncContacted(); // calls since last time count as contact (opt-in)
  WidgetsBinding.instance.addPostFrameCallback((_) async {
    await notifications.handleLaunchNotification();
    // The notification permission is asked after the welcome tour (HomeShell).
  });
}

import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'data/database.dart';
import 'data/repositories.dart';
import 'services/notifications.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppDatabase.instance.db; // open + migrate before first frame
  await const SettingsRepository().loadPrefs();

  final notifications = NotificationService.instance;
  notifications.onResponse = handleNotificationResponse;
  await notifications.init();

  runApp(const PeoplesApp());
  WidgetsBinding.instance.addPostFrameCallback((_) async {
    await notifications.handleLaunchNotification();
    await notifications.requestPermissionOnce();
  });
}

import 'package:home_widget/home_widget.dart';

import 'app_lock.dart';
import 'daily_briefing.dart';

/// Pushes today's items to the home-screen widget. With app lock on, the
/// widget shows only a count, never names.
Future<void> updateHomeWidget(List<BriefingItem> today) async {
  try {
    final title = today.isEmpty
        ? 'All clear today'
        : 'Today: ${today.length} thing${today.length == 1 ? '' : 's'}';
    final lines = AppLock.instance.enabled
        ? 'Open the app to see them.'
        : today.isEmpty
            ? 'Nothing needs you. Maybe say hi to someone?'
            : today.take(4).map((i) => '• ${i.text}').join('\n');
    await HomeWidget.saveWidgetData<String>('title', title);
    await HomeWidget.saveWidgetData<String>('lines', lines);
    await HomeWidget.updateWidget(androidName: 'PeopleWidgetProvider');
  } catch (_) {
    // No widget placed, or not supported: nothing to update.
  }
}

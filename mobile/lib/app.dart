import 'package:material_ui/material_ui.dart';

import 'data/repositories.dart';
import 'models/records.dart';
import 'screens/briefing_screen.dart';
import 'screens/commitment_form_screen.dart';
import 'screens/home_screen.dart';
import 'screens/people_list_screen.dart';
import 'screens/person_profile_screen.dart';
import 'screens/promises_screen.dart';
import 'screens/search_screen.dart';
import 'screens/settings_screen.dart';
import 'services/ai_api.dart';
import 'services/app_lock.dart';
import 'services/call_history.dart';
import 'services/appearance.dart';
import 'services/notifications.dart';
import 'widgets/lock_screen.dart';

final navigatorKey = GlobalKey<NavigatorState>();
final scaffoldMessengerKey = GlobalKey<ScaffoldMessengerState>();

void _toast(String message) => scaffoldMessengerKey.currentState
  ?..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(message)));

/// Handles a tap on a notification or one of its action buttons.
Future<void> handleNotificationResponse(String? payload, String? action) async {
  final parsed = parsePayload(payload);
  if (parsed == null) return;
  final (kind, id) = parsed;
  if (kind == 'briefing') {
    navigatorKey.currentState?.push(MaterialPageRoute(builder: (_) => const BriefingScreen()));
    return;
  }
  final now = DateTime.now();
  final nav = navigatorKey.currentState;

  if (kind == 'commitment') {
    const repo = CommitmentRepository();
    final c = await repo.get(id);
    if (c == null) return _toast('That promise no longer exists.');
    if (action == NotificationActions.done) {
      await repo.setStatus(c, CommitmentStatus.completed);
      return _toast('Marked "${c.description}" as done.');
    }
    if (action == NotificationActions.snooze) {
      await repo.reschedule(c, c.snoozedDueDate(now), snooze: true);
      return _toast('Snoozed by a day.');
    }
    nav?.push(MaterialPageRoute(builder: (_) => CommitmentFormScreen(commitment: c)));
    return;
  }

  if (kind == 'person') {
    const repo = PeopleRepository();
    final p = await repo.get(id);
    if (p == null) return;
    if (action == NotificationActions.contacted) {
      await repo.markContacted(p, now);
      return _toast('Marked ${p.name} as contacted.');
    }
    if (action == NotificationActions.snooze) {
      await repo.snoozeFollowUp(p, now);
      return _toast('Follow-up snoozed by a day.');
    }
    nav?.push(MaterialPageRoute(builder: (_) => PersonProfileScreen(personId: id)));
  }
}

class PeoplesApp extends StatelessWidget {
  const PeoplesApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: Appearance.notifier,
      builder: (context, prefs, _) => _app(prefs.$1, Appearance.accents[prefs.$2]!),
    );
  }

  Widget _app(ThemeMode mode, Color seed) {
    return MaterialApp(
      navigatorKey: navigatorKey,
      scaffoldMessengerKey: scaffoldMessengerKey,
      title: "People's App",
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: seed, useMaterial3: true),
      darkTheme: ThemeData(
          colorSchemeSeed: seed, brightness: Brightness.dark, useMaterial3: true),
      themeMode: mode,
      home: const HomeShell(),
      // The lock screen sits above the navigator, covering every page/dialog.
      builder: (context, child) => ListenableBuilder(
        listenable: AppLock.instance,
        builder: (context, _) => Stack(children: [
          child!,
          if (AppLock.instance.locked) const LockScreen(),
        ]),
      ),
    );
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  /// Coming back to the app re-registers reminders: Android or the phone
  /// vendor may have dropped alarms while we were in the background, and the
  /// user may have just changed the exact-alarm permission in system settings.
  late final AppLifecycleListener _lifecycle = AppLifecycleListener(
    onPause: () => AppLock.instance.onBackgrounded(),
    onResume: () {
      AppLock.instance.onResumed();
      NotificationService.instance.refreshAll();
      AiApi().warmUp();
      CallHistory.syncContacted();
    },
  );

  @override
  void initState() {
    super.initState();
    _lifecycle; // start listening
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  /// Tabs are built the first time they are opened (then kept alive), so
  /// launch only pays for the Home tab.
  final _visited = <int>{0};

  void _goTo(int i) => setState(() {
        _index = i;
        _visited.add(i);
      });

  Widget _page(int i) => switch (i) {
        0 => HomeScreen(onOpenTab: _goTo),
        1 => const PeopleListScreen(),
        2 => const PromisesScreen(),
        3 => const SearchScreen(),
        _ => const SettingsScreen(),
      };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: [
          for (var i = 0; i < 5; i++) _visited.contains(i) ? _page(i) : const SizedBox.shrink(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: _goTo,
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: 'Home'),
          NavigationDestination(icon: Icon(Icons.people_outline), selectedIcon: Icon(Icons.people), label: 'People'),
          NavigationDestination(icon: Icon(Icons.task_alt_outlined), selectedIcon: Icon(Icons.task_alt), label: 'Promises'),
          NavigationDestination(icon: Icon(Icons.search), label: 'Search'),
          NavigationDestination(icon: Icon(Icons.settings_outlined), selectedIcon: Icon(Icons.settings), label: 'Settings'),
        ],
      ),
    );
  }
}

/// Tab indices, used by quick actions on the dashboard.
class Tabs {
  static const people = 1;
  static const promises = 2;
  static const search = 3;
}

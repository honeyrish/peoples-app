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
import 'screens/welcome_screen.dart';
import 'services/ai_api.dart';
import 'services/app_lock.dart';
import 'services/call_history.dart';
import 'services/appearance.dart';
import 'services/notifications.dart';
import 'theme.dart';
import 'widgets/tips.dart';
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
      theme: buildTheme(seed, Brightness.light),
      darkTheme: buildTheme(seed, Brightness.dark),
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
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!await WelcomeScreen.seen() && mounted) {
        await Navigator.push(context, MaterialPageRoute(builder: (_) => const WelcomeScreen()));
      }
      // Ask for notifications once the tour has explained what they're for.
      await NotificationService.instance.requestPermissionOnce();
      if (mounted) await showTipOnce(context, Tip.home);
    });
  }

  static const _tabTips = [Tip.home, Tip.people, Tip.promises, Tip.search, Tip.settings];

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  /// Tabs are built the first time they are opened (then kept alive), so
  /// launch only pays for the Home tab.
  final _visited = <int>{0};

  void _goTo(int i) {
    setState(() {
      _index = i;
      _visited.add(i);
    });
    if (i > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) => showTipOnce(context, _tabTips[i]));
    }
  }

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
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(
                color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.4)),
          ),
        ),
        child: NavigationBar(
          selectedIndex: _index,
          onDestinationSelected: _goTo,
          destinations: const [
            NavigationDestination(
                icon: Icon(Icons.space_dashboard_outlined),
                selectedIcon: Icon(Icons.space_dashboard_rounded),
                label: 'Home'),
            NavigationDestination(
                icon: Icon(Icons.people_outline_rounded),
                selectedIcon: Icon(Icons.people_rounded),
                label: 'People'),
            NavigationDestination(
                icon: Icon(Icons.task_alt_outlined),
                selectedIcon: Icon(Icons.task_alt_rounded),
                label: 'Promises'),
            NavigationDestination(
                icon: Icon(Icons.search_rounded),
                selectedIcon: Icon(Icons.manage_search_rounded),
                label: 'Search'),
            NavigationDestination(
                icon: Icon(Icons.tune_outlined),
                selectedIcon: Icon(Icons.tune_rounded),
                label: 'Settings'),
          ],
        ),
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

import 'package:material_ui/material_ui.dart';

import 'data/repositories.dart';
import 'models/records.dart';
import 'screens/commitment_form_screen.dart';
import 'screens/home_screen.dart';
import 'screens/people_list_screen.dart';
import 'screens/person_profile_screen.dart';
import 'screens/promises_screen.dart';
import 'screens/search_screen.dart';
import 'screens/settings_screen.dart';
import 'services/notifications.dart';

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
      final base = c.dueDate != null && c.dueDate!.isAfter(now) ? c.dueDate! : now;
      await repo.reschedule(c, base.add(const Duration(days: 1)), snooze: true);
      return _toast('Snoozed until tomorrow.');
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
      await repo.rescheduleFollowUp(p, now.add(const Duration(days: 1)), snooze: true);
      return _toast('Follow-up snoozed until tomorrow.');
    }
    nav?.push(MaterialPageRoute(builder: (_) => PersonProfileScreen(personId: id)));
  }
}

class PeoplesApp extends StatelessWidget {
  const PeoplesApp({super.key});

  @override
  Widget build(BuildContext context) {
    const seed = Color(0xFF3F6E8C);
    return MaterialApp(
      navigatorKey: navigatorKey,
      scaffoldMessengerKey: scaffoldMessengerKey,
      title: "People's App",
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: seed, useMaterial3: true),
      darkTheme: ThemeData(
          colorSchemeSeed: seed, brightness: Brightness.dark, useMaterial3: true),
      home: const HomeShell(),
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

  void _goTo(int i) => setState(() => _index = i);

  @override
  Widget build(BuildContext context) {
    final pages = [
      HomeScreen(onOpenTab: _goTo),
      const PeopleListScreen(),
      const PromisesScreen(),
      const SearchScreen(),
      const SettingsScreen(),
    ];
    return Scaffold(
      body: IndexedStack(index: _index, children: pages),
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

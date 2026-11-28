import 'package:material_ui/material_ui.dart';

import 'data/database.dart';
import 'data/repositories.dart';
import 'models/records.dart';
import 'screens/ai_review_screen.dart';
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
import 'services/incoming.dart';
import 'services/notification_actions.dart';
import 'services/notifications.dart';
import 'services/offline_queue.dart';
import 'services/reminder_planner.dart';
import 'theme.dart';
import 'widgets/check_in_sheet.dart';
import 'widgets/person_ai_sheets.dart';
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
  final nav = navigatorKey.currentState;

  // Buttons like "Mark done" or "Tonight" (normally handled in the
  // background; this covers taps while the app is open).
  final done = await applyQuickAction(payload, action, DateTime.now());
  if (done != null) return _toast(done);

  if (kind == 'commitment') {
    final c = await const CommitmentRepository().get(id);
    if (c == null) return _toast('That promise no longer exists.');
    nav?.push(MaterialPageRoute(builder: (_) => CommitmentFormScreen(commitment: c)));
    return;
  }

  if (kind == 'person') {
    final p = await const PeopleRepository().get(id);
    if (p == null) return;
    nav?.push(MaterialPageRoute(builder: (_) => PersonProfileScreen(personId: id)));
    return;
  }

  // "How did it go?": a drafted message to send.
  if (kind == ReminderPayload.checkIn) {
    final ctx = nav?.overlay?.context;
    if (ctx != null && ctx.mounted) await showCheckInSheet(ctx, id);
    return;
  }

  // Birthday in a week: gift ideas; meeting soon: the brief.
  if (kind == ReminderPayload.gift || kind == ReminderPayload.meet) {
    final p = await const PeopleRepository().get(id);
    if (p == null || nav == null) return;
    nav.push(MaterialPageRoute(builder: (_) => PersonProfileScreen(personId: id)));
    final ctx = nav.overlay?.context;
    if (ctx == null) return;
    await Future<void>.delayed(const Duration(milliseconds: 400));
    if (!ctx.mounted) return;
    if (kind == ReminderPayload.gift) {
      await showGiftIdeas(ctx, p);
    } else {
      await showMeetBrief(ctx, p);
    }
    return;
  }

  // A note the AI went through while you were away.
  if (kind == 'pending') {
    await openPendingNote(id);
  }
}

/// Opens the review screen for a processed offline note.
Future<void> openPendingNote(int id) async {
  final nav = navigatorKey.currentState;
  final all = await const PendingNoteRepository().all();
  final n = all.where((n) => n.id == id).firstOrNull;
  if (n == null || nav == null) return;
  final result = OfflineQueue.resultOf(n);
  final person = await const PeopleRepository().get(n.personId);
  if (result == null || person == null) return;
  final now = DateTime.now();
  final saved = await nav.push<bool>(MaterialPageRoute(
    builder: (_) => AiReviewScreen(
      person: person,
      conversation: Conversation(
        personId: person.id!,
        conversationDate: n.conversationDate,
        rawNote: n.rawNote,
        title: n.title,
        createdAt: now,
        updatedAt: now,
      ),
      result: result,
    ),
  ));
  if (saved == true) await const PendingNoteRepository().delete(id);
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
      // Notification buttons may have changed data in the background.
      notifyDataChanged();
      NotificationService.instance.refreshAll();
      AiApi().warmUp();
      CallHistory.syncContacted();
      OfflineQueue.instance.start();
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
      // Opened by sharing, the after-call notification or the quick tile.
      await Incoming.init(() => navigatorKey.currentState);
      OfflineQueue.instance.start();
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

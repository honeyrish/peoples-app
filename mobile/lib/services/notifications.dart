import 'dart:async';
import 'dart:io';
import 'dart:ui' show DartPluginRegistrant;

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart' hide Person;
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../data/database.dart';
import '../data/repositories.dart';
import '../models/person.dart';
import '../models/records.dart';
import 'calendar_meetings.dart';
import 'daily_briefing.dart';
import 'home_widget_sync.dart';
import 'notification_actions.dart';
import 'reminder_planner.dart';

/// Notification action ids (handled in the app, see `app.dart`). Quick
/// actions (done, snoozes) are in [QuickActions] and also work in the
/// background.
class NotificationActions {
  static const done = QuickActions.done;
  static const contacted = QuickActions.contacted;
  static const snooze = QuickActions.tomorrow;

  /// Open WhatsApp/SMS with a drafted check-in message.
  static const message = 'message';

  /// Open gift & plan ideas.
  static const ideas = 'ideas';
}

/// Runs when a notification button is pressed while the app is closed (in a
/// background isolate): applies the action, then reschedules reminders.
@pragma('vm:entry-point')
Future<void> notificationTapBackground(NotificationResponse r) async {
  DartPluginRegistrant.ensureInitialized();
  try {
    await const SettingsRepository().loadPrefs();
    final done = await applyQuickAction(r.payload, r.actionId, DateTime.now());
    if (done != null) await NotificationService.instance.init(background: true);
  } catch (e) {
    debugPrint('Background notification action failed: $e');
  }
}

/// Bumped whenever the set of scheduled reminders changes.
final remindersChanged = ValueNotifier<int>(0);

/// Wraps flutter_local_notifications and keeps OS notifications in step with
/// the app's data. The `reminder` table is the source of truth: each row id is
/// the notification id, and [sync] reconciles rows and OS state with what
/// [planReminders] says should exist.
class NotificationService {
  NotificationService._();
  static final instance = NotificationService._();

  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;
  bool _syncing = false;
  bool _dirty = false;

  /// True until the first sync of this app launch has re-registered alarms.
  bool _refreshOnNextSync = true;
  Timer? _debounce;

  /// Called with (payload, actionId) when the user taps a notification or
  /// one of its actions. Set by the app before [init].
  void Function(String? payload, String? actionId)? onResponse;

  static const _channel = AndroidNotificationDetails(
    'reminders',
    'Reminders',
    channelDescription: 'Follow-ups, promises and important dates',
    importance: Importance.high,
    priority: Priority.high,
  );

  /// With [background] (a notification button pressed while the app is
  /// closed) it syncs once and returns when done, without listening for data
  /// changes.
  Future<void> init({bool background = false}) async {
    tzdata.initializeTimeZones();
    try {
      final info = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(info.identifier));
    } catch (e) {
      debugPrint('Could not determine local time zone, using UTC: $e');
    }
    await _plugin.initialize(
      settings: InitializationSettings(
        android: const AndroidInitializationSettings('ic_stat_notify'),
        // iOS: don't prompt at startup (we ask once after the first frame,
        // like Android); action buttons must be declared as categories.
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestSoundPermission: false,
          requestBadgePermission: false,
          notificationCategories: [
            DarwinNotificationCategory(ReminderType.commitment, actions: [
              DarwinNotificationAction.plain(NotificationActions.done, 'Mark done',
                  options: {DarwinNotificationActionOption.foreground}),
              DarwinNotificationAction.plain(NotificationActions.snooze, 'Snooze 1 day',
                  options: {DarwinNotificationActionOption.foreground}),
            ]),
            DarwinNotificationCategory(ReminderType.followUp, actions: [
              DarwinNotificationAction.plain(NotificationActions.contacted, 'Contacted',
                  options: {DarwinNotificationActionOption.foreground}),
              DarwinNotificationAction.plain(NotificationActions.snooze, 'Snooze 1 day',
                  options: {DarwinNotificationActionOption.foreground}),
            ]),
          ],
        ),
      ),
      onDidReceiveNotificationResponse: (r) => onResponse?.call(r.payload, r.actionId),
      onDidReceiveBackgroundNotificationResponse: notificationTapBackground,
    );
    _ready = true;
    if (background) {
      _refreshOnNextSync = false;
      await sync();
      return;
    }

    // Resync shortly after any data change (debounced), and once now.
    dataChanged.addListener(_scheduleSync);
    unawaited(sync());
  }

  /// Shows a notification now (e.g. "Your note is ready to review").
  Future<void> showNow(int id, String title, String body, String payload) => _plugin.show(
        id: id,
        title: title,
        body: body,
        payload: payload,
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            _channel.channelId,
            _channel.channelName,
            channelDescription: _channel.channelDescription,
            importance: Importance.defaultImportance,
            styleInformation: BigTextStyleInformation(body),
            visibility: _hideOnLockScreen ? NotificationVisibility.secret : null,
          ),
        ),
      );

  /// With app lock on, notifications show nothing on a secure lock screen.
  bool _hideOnLockScreen = false;

  /// If the app was cold-started by tapping a notification, handle it.
  Future<void> handleLaunchNotification() async {
    final details = await _plugin.getNotificationAppLaunchDetails();
    final r = details?.notificationResponse;
    if (details?.didNotificationLaunchApp == true && r != null) {
      onResponse?.call(r.payload, r.actionId);
    }
  }

  /// On first launch (reminders on, never asked before), shows the system
  /// notification-permission prompt once.
  Future<void> requestPermissionOnce() async {
    const settings = SettingsRepository();
    const key = 'notification_permission_asked';
    // The flag lives in the database, which Android's own backup copies to a
    // new phone; the marker in the (never backed-up) cache folder tells us
    // whether *this* install already asked.
    final marker = File('${Directory.systemTemp.path}/notification_permission_asked');
    if (!SettingsRepository.prefs.enabled) return;
    if (await settings.get(key) == 'true' && await marker.exists()) return;
    await settings.set(key, 'true');
    try {
      await marker.writeAsString('1');
    } on FileSystemException {
      // Asking again next launch is harmless.
    }
    if (!await permissionGranted()) await requestPermission();
  }

  IOSFlutterLocalNotificationsPlugin? get _ios =>
      _plugin.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>();

  /// Asks for notification permission (Android 13+, iOS). Returns whether granted.
  Future<bool> requestPermission() async {
    final ios = _ios;
    if (ios != null) {
      return await ios.requestPermissions(alert: true, sound: true, badge: true) ?? false;
    }
    return await _android?.requestNotificationsPermission() ?? true;
  }

  Future<bool> permissionGranted() async {
    final ios = _ios;
    if (ios != null) return (await ios.checkPermissions())?.isEnabled ?? false;
    return await _android?.areNotificationsEnabled() ?? true;
  }

  AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();

  /// Whether exact alarms are allowed (always true before Android 12).
  Future<bool> canScheduleExact() async => await _android?.canScheduleExactNotifications() ?? true;

  /// Opens Android's "Alarms & reminders" page for this app.
  Future<void> requestExactPermission() async => _android?.requestExactAlarmsPermission();

  /// Opens this app's notification settings (channels, sound, lock screen).
  Future<bool> openNotificationSettings() async =>
      await _android?.openAppNotificationSettings() ?? false;

  /// The delivery mode actually used: exact only when the user asked for it
  /// and Android currently allows it (the permission can be revoked anytime).
  Future<bool> exactActive() async =>
      SettingsRepository.prefs.exactTiming && await canScheduleExact();

  /// Re-registers every future reminder with Android (e.g. after returning to
  /// the app, or when the delivery mode changed).
  Future<void> refreshAll() {
    _refreshOnNextSync = true;
    return sync();
  }

  /// Shows a notification immediately (used by "Send test notification").
  Future<void> showTest() => _plugin.show(
        id: 0,
        title: "People's App",
        body: 'Notifications are working.',
        notificationDetails: const NotificationDetails(android: _channel),
      );

  void _scheduleSync() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 600), () => unawaited(sync()));
  }

  /// Brings scheduled notifications in line with current data. Safe to call
  /// often: concurrent calls are coalesced into one extra run.
  Future<void> sync() async {
    if (!_ready) return;
    if (_syncing) {
      _dirty = true;
      return;
    }
    _syncing = true;
    try {
      do {
        _dirty = false;
        await _syncOnce();
      } while (_dirty);
    } catch (e, st) {
      debugPrint('Reminder sync failed: $e\n$st');
    } finally {
      _syncing = false;
    }
  }

  Future<void> _syncOnce() async {
    const reminders = ReminderRepository();
    final prefs = await const SettingsRepository().loadPrefs();
    final now = DateTime.now();
    _hideOnLockScreen = await const SettingsRepository().get('app_lock_enabled') == 'true';

    final people = await const PeopleRepository().list();
    final open = await const CommitmentRepository().open();
    final dates = await const ImportantDateRepository().all();
    final planned = planReminders(
      now: now,
      prefs: prefs,
      people: people,
      openCommitments: open,
      importantDates: dates,
      meetings: prefs.enabled ? await CalendarMeetings.upcoming(people, open, now) : const [],
    );
    var existing = await reminders.scheduled();

    // Android drops an app's alarms on "Force stop" (and some vendors do so
    // when killing apps), while our table still says "scheduled". Once per
    // launch, release every *future* reminder so the diff below registers it
    // again. Past ones were already delivered and are kept, so they are never
    // re-sent.
    if (_refreshOnNextSync) {
      _refreshOnNextSync = false;
      final soon = now.add(const Duration(seconds: 10));
      final future = [for (final e in existing) if (e.scheduledAt.isAfter(soon)) e];
      for (final e in future) {
        await _plugin.cancel(id: e.id);
      }
      await reminders.setStatus([for (final e in future) e.id], 'cancelled');
      existing = [for (final e in existing) if (!e.scheduledAt.isAfter(soon)) e];
    }

    final diff = diffReminders(existing, planned);
    final mode = (prefs.exactTiming && await canScheduleExact())
        ? AndroidScheduleMode.exactAllowWhileIdle
        // Inexact needs no special permission; Android may deliver a few
        // minutes late.
        : AndroidScheduleMode.inexactAllowWhileIdle;

    for (final e in diff.toCancel) {
      await _plugin.cancel(id: e.id);
    }
    await reminders.setStatus([for (final e in diff.toCancel) e.id], 'cancelled');

    for (final r in diff.toSchedule) {
      final id = await reminders.insert(r);
      var at = r.scheduledAt;
      final earliest = now.add(const Duration(seconds: 10));
      if (at.isBefore(earliest)) at = earliest;
      await _plugin.zonedSchedule(
        id: id,
        scheduledDate: tz.TZDateTime.from(at, tz.local),
        notificationDetails: NotificationDetails(
          android: _details(r),
          // The category attaches the iOS action buttons declared in init().
          iOS: DarwinNotificationDetails(categoryIdentifier: r.type),
        ),
        androidScheduleMode: mode,
        title: r.title,
        body: r.body,
        payload: r.payload,
      );
    }

    await _scheduleBriefings(prefs, now, mode, people, open, dates);
    await updateHomeWidget(
        buildBriefing(day: now, people: people, openCommitments: open, importantDates: dates));

    // Cancel OS notifications whose rows vanished (e.g. cascaded deletes).
    // Briefings have their own id range and no rows.
    final live = {for (final e in await reminders.scheduled()) e.id};
    for (final p in await _plugin.pendingNotificationRequests()) {
      if (p.id < briefingIdBase && !live.contains(p.id)) await _plugin.cancel(id: p.id);
    }
    await reminders.prune(now);

    if (diff.toCancel.isNotEmpty || diff.toSchedule.isNotEmpty) remindersChanged.value++;
  }

  /// Notification ids for the next mornings' briefings (no reminder rows).
  static const briefingIdBase = 2000000;
  static const _briefingDays = 3;

  /// Schedules the morning briefing for the next few days with that day's
  /// items. Rebuilt on every sync, so it stays current as data changes.
  Future<void> _scheduleBriefings(ReminderPrefs prefs, DateTime now, AndroidScheduleMode mode,
      List<Person> people, List<Commitment> open, List<ImportantDate> dates) async {
    final settings = await const SettingsRepository().briefingSettings();
    for (var i = 0; i < _briefingDays; i++) {
      await _plugin.cancel(id: briefingIdBase + i);
    }
    if (!prefs.enabled || !settings.$1) return;
    final today = DateTime(now.year, now.month, now.day);
    var slot = 0;
    for (var offset = 0; offset <= _briefingDays && slot < _briefingDays; offset++) {
      final day = today.add(Duration(days: offset));
      final at = day.add(Duration(minutes: settings.$2));
      if (!at.isAfter(now)) continue;
      final note = briefingNotification(
          buildBriefing(day: day, people: people, openCommitments: open, importantDates: dates));
      final id = briefingIdBase + slot++;
      if (note == null) continue;
      await _plugin.zonedSchedule(
        id: id,
        scheduledDate: tz.TZDateTime.from(at, tz.local),
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            'briefing',
            'Daily briefing',
            channelDescription: 'A morning summary of who and what needs you today',
            importance: Importance.defaultImportance,
            styleInformation: BigTextStyleInformation(note.$2),
            icon: 'ic_stat_notify',
            visibility: _hideOnLockScreen ? NotificationVisibility.secret : null,
          ),
        ),
        androidScheduleMode: mode,
        title: note.$1,
        body: note.$2,
        payload: 'briefing:0',
      );
    }
  }

  AndroidNotificationDetails _details(PlannedReminder r) {
    // Android shows at most three buttons: the main action and two snoozes.
    // They work without opening the app.
    final later = laterSnoozeFor(r.scheduledAt);
    final snoozes = [
      AndroidNotificationAction(later.$1, later.$2),
      const AndroidNotificationAction(QuickActions.tomorrow, 'Tomorrow'),
    ];
    final payload = r.payload;
    final List<AndroidNotificationAction> actions = switch (r.type) {
      ReminderType.commitment => [
          const AndroidNotificationAction(QuickActions.done, 'Mark done'),
          ...snoozes,
        ],
      ReminderType.followUp => [
          const AndroidNotificationAction(QuickActions.contacted, 'Contacted'),
          ...snoozes,
        ],
      _ when payload.startsWith('${ReminderPayload.checkIn}:') => const [
          AndroidNotificationAction(NotificationActions.message, 'Send a message',
              showsUserInterface: true),
        ],
      _ when payload.startsWith('${ReminderPayload.gift}:') => const [
          AndroidNotificationAction(NotificationActions.ideas, 'Gift ideas',
              showsUserInterface: true),
        ],
      _ => const [],
    };
    return AndroidNotificationDetails(
      _channel.channelId,
      _channel.channelName,
      channelDescription: _channel.channelDescription,
      importance: _channel.importance,
      priority: _channel.priority,
      actions: actions,
      styleInformation: BigTextStyleInformation(r.body),
      // With app lock on, show nothing on a secure lock screen (the phone must
      // be unlocked to see who or what the reminder is about).
      visibility: _hideOnLockScreen ? NotificationVisibility.secret : null,
    );
  }
}

/// Parses a notification payload like "commitment:12" or "person:3".
(String, int)? parsePayload(String? payload) {
  if (payload == null) return null;
  final i = payload.indexOf(':');
  if (i < 0) return null;
  final id = int.tryParse(payload.substring(i + 1));
  return id == null ? null : (payload.substring(0, i), id);
}

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../data/database.dart';
import '../data/repositories.dart';
import 'reminder_planner.dart';

/// Notification action ids (handled in the app, see `app.dart`).
class NotificationActions {
  static const done = 'done';
  static const contacted = 'contacted';
  static const snooze = 'snooze';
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

  Future<void> init() async {
    tzdata.initializeTimeZones();
    try {
      final info = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(info.identifier));
    } catch (e) {
      debugPrint('Could not determine local time zone, using UTC: $e');
    }
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('ic_stat_notify'),
      ),
      onDidReceiveNotificationResponse: (r) => onResponse?.call(r.payload, r.actionId),
    );
    _ready = true;

    // Resync shortly after any data change (debounced), and once now.
    dataChanged.addListener(_scheduleSync);
    unawaited(sync());
  }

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
    if (!SettingsRepository.prefs.enabled || await settings.get(key) == 'true') return;
    await settings.set(key, 'true');
    if (!await permissionGranted()) await requestPermission();
  }

  /// Asks for the Android 13+ notification permission. Returns whether granted.
  Future<bool> requestPermission() async {
    final android =
        _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    return await android?.requestNotificationsPermission() ?? true;
  }

  Future<bool> permissionGranted() async {
    final android =
        _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    return await android?.areNotificationsEnabled() ?? true;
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

    final planned = planReminders(
      now: now,
      prefs: prefs,
      people: await const PeopleRepository().list(),
      openCommitments: await const CommitmentRepository().open(),
      importantDates: await const ImportantDateRepository().all(),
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
        notificationDetails: NotificationDetails(android: _details(r)),
        // Inexact keeps us clear of the exact-alarm permission; Android may
        // deliver a few minutes late, which is fine for these reminders.
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        title: r.title,
        body: r.body,
        payload: r.payload,
      );
    }

    // Cancel OS notifications whose rows vanished (e.g. cascaded deletes).
    final live = {for (final e in await reminders.scheduled()) e.id};
    for (final p in await _plugin.pendingNotificationRequests()) {
      if (!live.contains(p.id)) await _plugin.cancel(id: p.id);
    }
    await reminders.prune(now);

    if (diff.toCancel.isNotEmpty || diff.toSchedule.isNotEmpty) remindersChanged.value++;
  }

  AndroidNotificationDetails _details(PlannedReminder r) {
    final List<AndroidNotificationAction> actions = switch (r.type) {
      ReminderType.commitment => const [
          AndroidNotificationAction(NotificationActions.done, 'Mark done',
              showsUserInterface: true),
          AndroidNotificationAction(NotificationActions.snooze, 'Snooze 1 day',
              showsUserInterface: true),
        ],
      ReminderType.followUp => const [
          AndroidNotificationAction(NotificationActions.contacted, 'Contacted',
              showsUserInterface: true),
          AndroidNotificationAction(NotificationActions.snooze, 'Snooze 1 day',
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

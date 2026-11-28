import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:flutter/services.dart' show Uint8List;
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/repositories.dart';
import '../services/ai_api.dart' show backendUrlProblem;
import '../services/app_lock.dart';
import '../services/appearance.dart';
import '../services/availability.dart';
import '../services/backup.dart';
import '../services/backup_crypto.dart';
import '../services/calendar_meetings.dart';
import '../services/call_history.dart';
import '../services/incoming.dart' show AfterCallNotes;
import '../services/follow_up.dart';
import '../services/notifications.dart';
import '../services/reminder_planner.dart';
import '../widgets/backup_dialogs.dart';
import '../widgets/common.dart';
import '../widgets/tips.dart';
import '../widgets/ui.dart';
import 'welcome_screen.dart';

const _appVersion = '1.0.0';
const _frequencyOptions = <int?, String>{
  null: 'No regular follow-up',
  3: 'Every 3 days',
  7: 'Weekly',
  14: 'Every 2 weeks',
  30: 'Monthly',
  90: 'Every 3 months',
};
const _weekdayLabels = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _leadOptions = {0: 'Only on the day', 1: '1 day before', 3: '3 days before', 7: '1 week before'};

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _url = TextEditingController();
  final _token = TextEditingController();
  static const _repo = SettingsRepository();
  ReminderPrefs _prefs = SettingsRepository.prefs;
  bool? _permission;
  bool? _exactAllowed;
  (bool, int) _briefing = (true, 8 * 60);
  String _voiceLanguage = '';
  bool _callsOn = false;
  bool _callsAuto = true;
  bool _tipsOn = true;
  bool _afterCallOn = false;
  bool _calendarOn = false;

  // Permissions can change in Android settings while we are away.
  late final AppLifecycleListener _lifecycle = AppLifecycleListener(onResume: _load);

  @override
  void initState() {
    super.initState();
    _lifecycle;
    _load();
  }

  Future<void> _load() async {
    _url.text = await _repo.get(SettingsRepository.backendUrl) ??
        SettingsRepository.defaultBackendUrl;
    _token.text = await _repo.get(SettingsRepository.appToken) ?? '';
    final prefs = await _repo.loadPrefs();
    final permission = await NotificationService.instance.permissionGranted();
    final exactAllowed = await NotificationService.instance.canScheduleExact();
    final briefing = await _repo.briefingSettings();
    final voice = await _repo.get('voice_language') ?? '';
    final callsOn = await CallHistory.enabled();
    final callsAuto = await CallHistory.autoMarkContacted();
    final tipsOn = await Tips.enabled();
    final afterCall = await AfterCallNotes.enabled();
    final calendar = await CalendarMeetings.enabled();
    if (mounted) {
      setState(() {
        _prefs = prefs;
        _permission = permission;
        _exactAllowed = exactAllowed;
        _briefing = briefing;
        _voiceLanguage = voice;
        _callsOn = callsOn;
        _callsAuto = callsAuto;
        _tipsOn = tipsOn;
        _afterCallOn = afterCall;
        _calendarOn = calendar;
      });
    }
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _url.dispose();
    _token.dispose();
    super.dispose();
  }

  Future<void> _toggleExact(bool on) async {
    if (on && _exactAllowed == false) {
      // Opens Android's "Alarms & reminders" page; _load() re-checks on return.
      await NotificationService.instance.requestExactPermission();
    }
    await _repo.savePrefs(_prefs.copyWith(exactTiming: on));
    setState(() => _prefs = _prefs.copyWith(exactTiming: on));
    await NotificationService.instance.refreshAll(); // re-register in the new mode
  }

  Future<void> _export() async {
    final choice = await showExportDialog(context);
    if (choice == null || !mounted) return;
    try {
      final now = DateTime.now();
      final day = now.toIso8601String().substring(0, 10);
      final encrypted = choice.password != null;
      final text = await withProgress<String>(context, encrypted ? 'Encrypting backup…' : 'Preparing backup…',
          () async {
        final json = await const BackupRepository().exportJson(now);
        return encrypted ? await BackupCrypto.encrypt(json, choice.password!) : json;
      });
      final name = 'peoples_app_backup_$day${encrypted ? '_encrypted' : ''}.json';
      final bytes = Uint8List.fromList(utf8.encode(text));
      if (choice.destination == BackupDestination.file) {
        final saved = await FilePicker.saveFile(
          fileName: name,
          bytes: bytes,
          mimeType: 'application/json',
          dialogTitle: 'Save backup',
        );
        if (mounted && saved != null) showSnack(context, 'Backup saved.');
      } else {
        // Shared via the system sheet (Google Drive, email, ...). The copy
        // lives in the app's private cache; old ones are cleared each time.
        final dir = Directory('${Directory.systemTemp.path}/backup_share');
        if (await dir.exists()) await dir.delete(recursive: true);
        await dir.create();
        final file = File('${dir.path}/$name');
        await file.writeAsBytes(bytes);
        await SharePlus.instance.share(ShareParams(
          files: [XFile(file.path, mimeType: 'application/json')],
          subject: "People's App backup $day",
        ));
      }
    } catch (e) {
      if (mounted) showSnack(context, 'Could not export the backup: $e');
    }
  }

  Future<void> _deleteAll() async {
    final ok = await confirm(
      context,
      'Delete all data?',
      'This permanently deletes every person, conversation, memory, promise and important date '
          'on this phone, and cancels their reminders. Settings are kept. This cannot be undone '
          '(export a backup first if you might need it).',
      action: 'Delete everything',
    );
    if (!ok) return;
    await const BackupRepository().deleteAllData();
    try {
      final photos = Directory('${(await getApplicationDocumentsDirectory()).path}/photos');
      if (await photos.exists()) await photos.delete(recursive: true);
    } on FileSystemException {
      // Nothing to remove.
    }
    await NotificationService.instance.refreshAll();
    if (mounted) showSnack(context, 'All data deleted.');
  }

  static String _n(int n, String one, String many) => '$n ${n == 1 ? one : many}';

  Future<void> _toggleLock(bool on) async {
    final result = await AppLock.instance.requestEnabled(on);
    if (!mounted) return;
    switch (result) {
      case UnlockResult.unlocked:
        showSnack(context, on ? 'App lock is on.' : 'App lock is off.');
        // Notification text visibility follows the lock setting.
        await NotificationService.instance.refreshAll();
      case UnlockResult.noScreenLock:
        showSnack(context, 'Set up a screen lock (PIN, pattern or fingerprint) in '
            'Android settings first.');
      case UnlockResult.unavailable:
        showSnack(context, 'App lock is not available on this device.');
      case UnlockResult.cancelled:
        break;
    }
  }

  Future<void> _import() async {
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['json'],
        dialogTitle: 'Choose a backup file',
      );
      if (files.isEmpty) return;
      var text = utf8.decode(await files.first.readAsBytes());
      if (BackupCrypto.isEncrypted(text)) {
        String? error;
        while (true) {
          if (!mounted) return;
          final password = await askBackupPassword(context, error: error);
          if (password == null || !mounted) return;
          try {
            text = await withProgress(
                context, 'Decrypting backup…', () => BackupCrypto.decrypt(text, password));
            break;
          } on BackupException catch (e) {
            if (!e.message.startsWith('Wrong password')) rethrow;
            error = e.message;
          }
        }
      }
      final backup = decodeBackup(text);
      if (!mounted) return;
      final when = backup.exportedAt == null ? '' : ' from ${formatDateTime(backup.exportedAt)}';
      final ok = await confirm(
        context,
        'Restore backup$when?',
        'It contains ${_n(backup.count('person'), 'person', 'people')}, '
            '${_n(backup.count('memory'), 'memory', 'memories')}, '
            '${_n(backup.count('commitment'), 'promise', 'promises')}, '
            '${_n(backup.count('conversation'), 'conversation', 'conversations')} and '
            '${_n(backup.count('important_date'), 'important date', 'important dates')}.\n\n'
            'Everything currently in the app will be REPLACED. This cannot be undone '
            '(export first if you want to keep it).',
        action: 'Replace',
      );
      if (!ok) return;
      await const BackupRepository().replaceAll(backup);
      await NotificationService.instance.refreshAll();
      await _load();
      if (mounted) showSnack(context, 'Backup restored.');
    } on BackupException catch (e) {
      if (mounted) showSnack(context, e.message);
    } catch (e) {
      if (mounted) showSnack(context, 'Could not restore: $e');
    }
  }

  Future<void> _showDeliveryHelp() => showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Reminders not arriving?'),
          content: const SingleChildScrollView(
            child: Text(
              'Some phones (especially Xiaomi, Huawei, OnePlus, Oppo, Vivo and Samsung) '
              'stop apps in the background to save battery, which can delay or drop reminders.\n\n'
              '• Turn on "Exact reminder times" above.\n'
              '• In Android settings, set this app\'s battery usage to "Unrestricted" '
              '(Settings › Apps › People\'s App › Battery).\n'
              '• Make sure the "Reminders" notification category is allowed.\n'
              '• Avoid "Force stop" — it cancels all alarms until you open the app again.\n\n'
              'Opening the app also re-registers all reminders.',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => launchUrl(Uri.parse('https://dontkillmyapp.com'),
                  mode: LaunchMode.externalApplication),
              child: const Text('Tips for my phone'),
            ),
            TextButton(
              onPressed: () => NotificationService.instance.openNotificationSettings(),
              child: const Text('Notification settings'),
            ),
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
          ],
        ),
      );

  Future<void> _saveBackend() async {
    final url = _url.text.trim();
    final problem = backendUrlProblem(url, release: kReleaseMode);
    if (problem != null) {
      showSnack(context, problem);
      return;
    }
    await _repo.set(SettingsRepository.backendUrl, url);
    await _repo.set(SettingsRepository.appToken, _token.text.trim());
    if (mounted) showSnack(context, 'Saved.');
  }

  /// Persists reminder preferences and resyncs notifications. When the
  /// availability window changed, follow-up dates are recalculated too.
  Future<void> _updatePrefs(ReminderPrefs next) async {
    final availabilityChanged = next.availability != _prefs.availability;
    setState(() => _prefs = next);
    await _repo.savePrefs(next);
    if (availabilityChanged) {
      final n = await const PeopleRepository().recalculateAllFollowUps();
      if (mounted && n > 0) showSnack(context, 'Updated $n follow-up date${n == 1 ? '' : 's'}.');
    }
    await NotificationService.instance.sync();
  }

  Future<void> _toggleNotifications(bool on) async {
    if (on) {
      final granted = await NotificationService.instance.requestPermission();
      if (mounted) setState(() => _permission = granted);
      if (!granted && mounted) {
        showSnack(context, 'Notifications are blocked. Allow them in Android settings.');
      }
    }
    await _updatePrefs(_prefs.copyWith(enabled: on));
  }

  Future<void> _pickMinutes(int current, ValueChanged<int> onPicked) async {
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: current ~/ 60, minute: current % 60),
    );
    if (t != null) onPicked(t.hour * 60 + t.minute);
  }

  String _fmt(int minutes) => minutes >= 24 * 60
      ? '24:00'
      : FollowUpScheduler.formatTime(minutes ~/ 60, minutes % 60);

  Widget _heading(String title, IconData icon) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Row(children: [
          IconBadge(icon, size: 34),
          const SizedBox(width: 12),
          Text(title, style: Theme.of(context).textTheme.titleMedium),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final a = _prefs.availability;
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _heading('Reminders', Icons.notifications_active_rounded),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Notifications'),
            subtitle: Text(_permission == false && _prefs.enabled
                ? 'Blocked by Android — tap to request permission'
                : 'Follow-ups, promises and important dates'),
            value: _prefs.enabled && _permission != false,
            onChanged: _toggleNotifications,
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            enabled: _prefs.enabled,
            leading: const Icon(Icons.alarm),
            title: const Text('Reminder time'),
            subtitle: Text('${_fmt(_prefs.reminderMinutes)} · for promises and dates without a time'),
            onTap: () => _pickMinutes(_prefs.reminderMinutes,
                (m) => _updatePrefs(_prefs.copyWith(reminderMinutes: m))),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            enabled: _prefs.enabled,
            leading: const Icon(Icons.event_note),
            title: const Text('Important dates'),
            trailing: DropdownButton<int>(
              value: _leadOptions.containsKey(_prefs.dateLeadDays) ? _prefs.dateLeadDays : 1,
              onChanged: _prefs.enabled
                  ? (v) => _updatePrefs(_prefs.copyWith(dateLeadDays: v ?? 1))
                  : null,
              items: [
                for (final e in _leadOptions.entries)
                  DropdownMenuItem(value: e.key, child: Text(e.value)),
              ],
            ),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            secondary: const Icon(Icons.card_giftcard_rounded),
            title: const Text('A week ahead for birthdays'),
            subtitle: const Text('An extra reminder 7 days before birthdays and anniversaries, '
                'with gift ideas'),
            value: _prefs.weekAheadGifts,
            onChanged: _prefs.enabled
                ? (v) => _updatePrefs(_prefs.copyWith(weekAheadGifts: v))
                : null,
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            secondary: const Icon(Icons.waving_hand_outlined),
            title: const Text('"How did it go?" check-ins'),
            subtitle: const Text('The day after an interview, exam, trip, hospital visit or move, '
                'with a message ready to send'),
            value: _prefs.checkIns,
            onChanged: _prefs.enabled ? (v) => _updatePrefs(_prefs.copyWith(checkIns: v)) : null,
          ),
          if (CalendarMeetings.supported)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              secondary: const Icon(Icons.event_available_outlined),
              title: const Text('Meeting briefs'),
              subtitle: const Text('30 minutes before a calendar event with someone you track, '
                  'a reminder of what you last talked about. Reads your calendar on this phone only.'),
              value: _calendarOn,
              onChanged: _prefs.enabled
                  ? (v) async {
                      final ok = await CalendarMeetings.setEnabled(v);
                      if (!context.mounted) return;
                      if (!ok) {
                        showSnack(context, 'Calendar permission was not given.');
                        return;
                      }
                      setState(() => _calendarOn = v);
                      await NotificationService.instance.refreshAll();
                    }
                  : null,
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              icon: const Icon(Icons.notifications_active_outlined),
              label: const Text('Send test notification'),
              onPressed: () async {
                if (await NotificationService.instance.requestPermission()) {
                  await NotificationService.instance.showTest();
                } else if (context.mounted) {
                  showSnack(context, 'Notifications are blocked in Android settings.');
                }
              },
            ),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            secondary: const Icon(Icons.timer_outlined),
            title: const Text('Exact reminder times'),
            subtitle: Text(_prefs.exactTiming && _exactAllowed == false
                ? 'Not allowed by Android — tap to allow under "Alarms & reminders"'
                : 'Remind at the exact minute instead of within a few minutes'),
            value: _prefs.exactTiming && _exactAllowed != false,
            onChanged: _prefs.enabled ? _toggleExact : null,
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.help_outline),
            title: const Text('Reminders not arriving?'),
            subtitle: const Text('Battery settings and phone-specific tips'),
            onTap: _showDeliveryHelp,
          ),
          const Divider(height: 32),
          _heading('Daily briefing', Icons.wb_sunny_rounded),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            secondary: const Icon(Icons.wb_sunny_outlined),
            title: const Text('Morning briefing notification'),
            subtitle: const Text("Who and what needs you today"),
            value: _briefing.$1,
            onChanged: (v) async {
              await _repo.setBriefing(enabled: v);
              setState(() => _briefing = (v, _briefing.$2));
              await NotificationService.instance.refreshAll();
            },
          ),
          if (_briefing.$1)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.schedule),
              title: const Text('Briefing time'),
              subtitle: Text(_fmt(_briefing.$2)),
              onTap: () => _pickMinutes(_briefing.$2, (m) async {
                await _repo.setBriefing(minutes: m);
                setState(() => _briefing = (_briefing.$1, m));
                await NotificationService.instance.refreshAll();
              }),
            ),
          const Divider(height: 32),
          _heading('Help & tips', Icons.lightbulb_rounded),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Show tips on first use'),
            subtitle: const Text('A short explanation the first time you open each screen'),
            value: _tipsOn,
            onChanged: (v) async {
              await Tips.setEnabled(v);
              setState(() => _tipsOn = v);
            },
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.replay_rounded),
            title: const Text('Show all tips again'),
            onTap: () async {
              await Tips.reset();
              setState(() => _tipsOn = true);
              if (context.mounted) showSnack(context, 'Tips will appear again as you use the app.');
            },
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.slideshow_rounded),
            title: const Text('Replay the welcome tour'),
            onTap: () => Navigator.push(
                context, MaterialPageRoute(builder: (_) => const WelcomeScreen())),
          ),
          const Divider(height: 32),
          _heading('Appearance', Icons.palette_rounded),
          ValueListenableBuilder(
            valueListenable: Appearance.notifier,
            builder: (context, a, _) => Column(children: [
              const SizedBox(height: 8),
              SegmentedButton<ThemeMode>(
                segments: const [
                  ButtonSegment(value: ThemeMode.system, label: Text('System'),
                      icon: Icon(Icons.brightness_auto)),
                  ButtonSegment(value: ThemeMode.light, label: Text('Light'),
                      icon: Icon(Icons.light_mode)),
                  ButtonSegment(value: ThemeMode.dark, label: Text('Dark'),
                      icon: Icon(Icons.dark_mode)),
                ],
                selected: {a.$1},
                onSelectionChanged: (s) => Appearance.setMode(s.first),
              ),
              const SizedBox(height: 12),
              Wrap(spacing: 12, children: [
                for (final e in Appearance.accents.entries)
                  Tooltip(
                    message: e.key,
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () => Appearance.setAccent(e.key),
                      child: CircleAvatar(
                        radius: 18,
                        backgroundColor: e.value,
                        child: a.$2 == e.key
                            ? const Icon(Icons.check, color: Colors.white, size: 20)
                            : null,
                      ),
                    ),
                  ),
              ]),
            ]),
          ),
          const Divider(height: 32),
          _heading('Voice & language', Icons.translate_rounded),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.translate),
            title: const Text('Voice notes and calls are in'),
            subtitle: const Text('Notes can be typed in English, Hindi or Hinglish'),
            trailing: DropdownButton<String>(
              value: _voiceLanguage,
              items: const [
                DropdownMenuItem(value: '', child: Text('Auto-detect')),
                DropdownMenuItem(value: 'en', child: Text('English')),
                DropdownMenuItem(value: 'hi', child: Text('Hindi')),
              ],
              onChanged: (v) async {
                await _repo.set('voice_language', v ?? '');
                setState(() => _voiceLanguage = v ?? '');
              },
            ),
          ),
          if (CallHistory.supported) ...[
            const Divider(height: 32),
            _heading('Phone calls', Icons.call_rounded),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              secondary: const Icon(Icons.call_outlined),
              title: const Text('Notice calls with your people'),
              subtitle: const Text('Reads your call history on this phone (nothing is uploaded) '
                  'to show recent calls on Home'),
              value: _callsOn,
              onChanged: (v) async {
                final ok = await CallHistory.setEnabled(v);
                if (!context.mounted) return;
                if (!ok) {
                  showSnack(context, 'Call history permission was not given.');
                  return;
                }
                setState(() => _callsOn = v);
                if (v) await CallHistory.syncContacted();
              },
            ),
            if (_callsOn)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                secondary: const Icon(Icons.check_circle_outline),
                title: const Text('Count calls as "contacted"'),
                subtitle: const Text('Calls of 20 seconds or more update the last-contacted date'),
                value: _callsAuto,
                onChanged: (v) async {
                  await CallHistory.setAutoMarkContacted(v);
                  setState(() => _callsAuto = v);
                },
              ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              secondary: const Icon(Icons.record_voice_over_outlined),
              title: const Text('After-call notes'),
              subtitle: const Text('When a call with someone you track ends, a notification asks '
                  '"Anything to remember?" with a one-tap voice note. Some phones limit this.'),
              value: _afterCallOn,
              onChanged: (v) async {
                final ok = await AfterCallNotes.setEnabled(v);
                if (!context.mounted) return;
                if (!ok) {
                  showSnack(context, 'Phone and call history permissions are needed for this.');
                  return;
                }
                setState(() => _afterCallOn = v);
                if (v) await NotificationService.instance.requestPermission();
              },
            ),
            const ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.dashboard_customize_outlined),
              title: Text('Quick note tile'),
              subtitle: Text('Swipe down from the top of the screen, tap the pencil to edit '
                  'the tiles, and drag "Quick note" in. One tap starts a voice note.'),
            ),
          ],
          const Divider(height: 32),
          _heading('Follow-up defaults', Icons.repeat_rounded),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.repeat),
            title: const Text('Contact frequency for new people'),
            trailing: DropdownButton<int?>(
              value: _frequencyOptions.containsKey(SettingsRepository.defaultFrequencyDays)
                  ? SettingsRepository.defaultFrequencyDays
                  : null,
              items: [
                for (final e in _frequencyOptions.entries)
                  DropdownMenuItem(value: e.key, child: Text(e.value)),
              ],
              onChanged: (v) async {
                await _repo.setDefaultFrequency(v);
                if (mounted) setState(() {});
              },
            ),
          ),
          const Divider(height: 32),
          _heading('Quiet hours', Icons.bedtime_rounded),
          const SizedBox(height: 4),
          Text('Reminders only arrive on these days and between these times. Anything due '
              'outside them waits until the window opens, so nothing buzzes late at night.',
              style: theme.textTheme.bodySmall),
          const SizedBox(height: 12),
          Wrap(
            spacing: 6,
            children: [
              for (var d = 1; d <= 7; d++)
                FilterChip(
                  label: Text(_weekdayLabels[d - 1]),
                  selected: a.allowsDay(d),
                  onSelected: (on) {
                    final days = a.days.isEmpty ? {1, 2, 3, 4, 5, 6, 7} : {...a.days};
                    on ? days.add(d) : days.remove(d);
                    if (days.isEmpty) {
                      showSnack(context, 'Keep at least one day.');
                      return;
                    }
                    _updatePrefs(_prefs.copyWith(
                        availability: Availability(
                            days: days.length == 7 ? const {} : days,
                            startMinutes: a.startMinutes,
                            endMinutes: a.endMinutes)));
                  },
                ),
            ],
          ),
          Row(children: [
            Expanded(
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('From'),
                subtitle: Text(_fmt(a.startMinutes)),
                onTap: () => _pickMinutes(a.startMinutes, (m) {
                  if (m >= a.endMinutes) {
                    showSnack(context, 'Start must be before end.');
                    return;
                  }
                  _updatePrefs(_prefs.copyWith(
                      availability: Availability(
                          days: a.days, startMinutes: m, endMinutes: a.endMinutes)));
                }),
              ),
            ),
            Expanded(
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Until'),
                subtitle: Text(_fmt(a.endMinutes)),
                onTap: () => _pickMinutes(a.endMinutes == 24 * 60 ? 23 * 60 + 59 : a.endMinutes,
                    (m) {
                  if (m <= a.startMinutes) {
                    showSnack(context, 'End must be after start.');
                    return;
                  }
                  _updatePrefs(_prefs.copyWith(
                      availability: Availability(
                          days: a.days, startMinutes: a.startMinutes, endMinutes: m)));
                }),
              ),
            ),
          ]),
          if (a != Availability.always)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => _updatePrefs(_prefs.copyWith(availability: Availability.always)),
                child: const Text('Reset to any time'),
              ),
            ),
          const Divider(height: 32),
          _heading('AI backend', Icons.cloud_rounded),
          const SizedBox(height: 12),
          TextField(
            controller: _url,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(
              labelText: 'Backend URL',
              helperText: 'Android emulator: http://10.0.2.2:5000. Use https in production.',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _token,
            obscureText: true,
            decoration: InputDecoration(
              labelText: 'App token (optional)',
              helperText: SettingsRepository.defaultAppToken.isEmpty
                  ? 'Must match APP_CLIENT_TOKEN on the backend.'
                  : 'Leave empty to use the token built into this app.',
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton(onPressed: _saveBackend, child: const Text('Save')),
          ),
          const Divider(height: 32),
          _heading('Backup', Icons.backup_rounded),
          const SizedBox(height: 4),
          Text('Your data lives on this phone. Android also backs it up to your Google '
              'account automatically (encrypted with your screen lock) when backup is on in '
              'Android settings, and restores it when you reinstall or set up a new phone.',
              style: theme.textTheme.bodySmall),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.upload_file),
            title: const Text('Export all data'),
            subtitle: const Text('Password-protected file, saved or shared to Google Drive'),
            onTap: _export,
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.restore),
            title: const Text('Restore from backup'),
            subtitle: const Text('Replaces everything currently in the app'),
            onTap: _import,
          ),
          const Divider(height: 32),
          _heading('App lock', Icons.lock_rounded),
          ListenableBuilder(
            listenable: AppLock.instance,
            builder: (context, _) {
              final lock = AppLock.instance;
              return Column(children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  secondary: const Icon(Icons.lock_outline),
                  title: const Text('Lock the app'),
                  subtitle: const Text('Unlock with fingerprint, face or your screen lock. '
                      'Also hides the app in Recent apps and notification text on the lock screen.'),
                  value: lock.enabled,
                  onChanged: _toggleLock,
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  enabled: lock.enabled,
                  leading: const Icon(Icons.timer_outlined),
                  title: const Text('Lock after leaving the app'),
                  trailing: DropdownButton<int>(
                    value: AutoLockPolicy.graceOptions.contains(lock.graceSeconds)
                        ? lock.graceSeconds
                        : AutoLockPolicy.defaultGraceSeconds,
                    onChanged: lock.enabled ? (v) => lock.setGraceSeconds(v!) : null,
                    items: const [
                      DropdownMenuItem(value: 0, child: Text('Immediately')),
                      DropdownMenuItem(value: 60, child: Text('After 1 minute')),
                      DropdownMenuItem(value: 300, child: Text('After 5 minutes')),
                    ],
                  ),
                ),
              ]);
            },
          ),
          const Divider(height: 32),
          const ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.lock_outline),
            title: Text('Privacy'),
            subtitle: Text('All data is stored on this device. Notes are sent to the backend '
                'only when you use an AI feature (Analyze with AI, Ask AI, Suggest with AI, '
                'voice notes); the backend stores nothing.'),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.delete_forever_outlined, color: theme.colorScheme.error),
            title: Text('Delete all data', style: TextStyle(color: theme.colorScheme.error)),
            subtitle: const Text('Every person, note, memory, promise and date on this phone'),
            onTap: _deleteAll,
          ),
          const Divider(height: 32),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.info_outline),
            title: const Text("About People's App"),
            subtitle: const Text('Version $_appVersion · AI-assisted personal relationship manager'),
            onTap: () => showAboutDialog(
              context: context,
              applicationName: "People's App",
              applicationVersion: _appVersion,
              children: const [
                Text('Remember the people in your life: what you talked about, what you '
                    'promised, and when to get back in touch.\n\n'
                    'Your data stays on this phone. AI features send only what they need to '
                    'your own backend, which stores nothing.'),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

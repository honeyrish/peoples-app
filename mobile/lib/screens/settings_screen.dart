import 'package:material_ui/material_ui.dart';

import '../data/repositories.dart';
import '../services/availability.dart';
import '../services/follow_up.dart';
import '../services/notifications.dart';
import '../services/reminder_planner.dart';
import '../widgets/common.dart';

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

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    _url.text = await _repo.get(SettingsRepository.backendUrl) ??
        SettingsRepository.defaultBackendUrl;
    _token.text = await _repo.get(SettingsRepository.appToken) ?? '';
    final prefs = await _repo.loadPrefs();
    final permission = await NotificationService.instance.permissionGranted();
    if (mounted) {
      setState(() {
        _prefs = prefs;
        _permission = permission;
      });
    }
  }

  @override
  void dispose() {
    _url.dispose();
    _token.dispose();
    super.dispose();
  }

  Future<void> _saveBackend() async {
    final url = _url.text.trim();
    final uri = Uri.tryParse(url);
    if (uri == null || !(uri.scheme == 'http' || uri.scheme == 'https') || uri.host.isEmpty) {
      showSnack(context, 'Enter a valid http(s) URL.');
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final a = _prefs.availability;
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('Reminders', style: theme.textTheme.titleMedium),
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
          const Divider(height: 32),
          Text('Availability', style: theme.textTheme.titleMedium),
          const SizedBox(height: 4),
          Text('Follow-ups and reminders are only scheduled inside this window.',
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
          Text('AI backend', style: theme.textTheme.titleMedium),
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
            decoration: const InputDecoration(
              labelText: 'App token (optional)',
              helperText: 'Must match APP_CLIENT_TOKEN on the backend.',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton(onPressed: _saveBackend, child: const Text('Save')),
          ),
          const Divider(height: 32),
          const ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.lock_outline),
            title: Text('Privacy'),
            subtitle: Text('All data is stored on this device. Notes are sent to the backend '
                'only when you tap "Analyze with AI".'),
          ),
          const ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.construction),
            title: Text('Coming soon'),
            subtitle: Text('App lock, export/backup.'),
          ),
        ],
      ),
    );
  }
}

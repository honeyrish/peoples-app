import 'package:material_ui/material_ui.dart';

import '../data/repositories.dart';
import '../models/person.dart';
import '../services/follow_up.dart';

const _frequencies = <int?, String>{
  null: 'No regular follow-up',
  3: 'Every 3 days',
  7: 'Weekly',
  14: 'Every 2 weeks',
  30: 'Monthly',
  90: 'Every 3 months',
};
const _weekdayLabels = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

/// Add (person == null) or edit a person. Pops with the person's id on save.
class PersonFormScreen extends StatefulWidget {
  final Person? person;
  const PersonFormScreen({super.key, this.person});

  @override
  State<PersonFormScreen> createState() => _PersonFormScreenState();
}

class _PersonFormScreenState extends State<PersonFormScreen> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.person?.name);
  late final _phone = TextEditingController(text: widget.person?.phone);
  late final _email = TextEditingController(text: widget.person?.email);
  late final _howMet = TextEditingController(text: widget.person?.howMet);
  late final _notes = TextEditingController(text: widget.person?.notes);
  late String? _category = widget.person?.category;
  late int? _frequency = widget.person?.contactFrequencyDays;
  late final Set<int> _days = {...?widget.person?.preferredDays};
  late String? _time = widget.person?.preferredTime;
  bool _saving = false;

  @override
  void dispose() {
    for (final c in [_name, _phone, _email, _howMet, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _trimOrNull(TextEditingController c) =>
      c.text.trim().isEmpty ? null : c.text.trim();

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _saving = true);
    final now = DateTime.now();
    final existing = widget.person;
    final days = _days.toList()..sort();
    final person = Person(
      id: existing?.id,
      name: _name.text.trim(),
      phone: _trimOrNull(_phone),
      email: _trimOrNull(_email),
      category: _category,
      profileImagePath: existing?.profileImagePath,
      howMet: _trimOrNull(_howMet),
      notes: _trimOrNull(_notes),
      contactFrequencyDays: _frequency,
      preferredDays: days,
      preferredTime: _time,
      lastContactedAt: existing?.lastContactedAt,
      // Recalculate whenever scheduling preferences may have changed.
      nextFollowUpAt: FollowUpScheduler.next(
        lastContact: existing?.lastContactedAt,
        frequencyDays: _frequency,
        preferredDays: days,
        preferredTime: _time,
        availability: SettingsRepository.prefs.availability,
        now: now,
      ),
      createdAt: existing?.createdAt ?? now,
      updatedAt: now,
    );
    const repo = PeopleRepository();
    final int id;
    if (existing == null) {
      id = await repo.insert(person);
    } else {
      await repo.update(person);
      id = existing.id!;
    }
    if (mounted) Navigator.pop(context, id);
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.person != null;
    return Scaffold(
      appBar: AppBar(
        title: Text(editing ? 'Edit person' : 'Add person'),
        actions: [
          TextButton(onPressed: _saving ? null : _save, child: const Text('Save')),
        ],
      ),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextFormField(
              controller: _name,
              autofocus: !editing,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Name *', border: OutlineInputBorder()),
              validator: (v) => (v == null || v.trim().isEmpty) ? 'Name is required' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: 'Phone', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(labelText: 'Email', border: OutlineInputBorder()),
              validator: (v) {
                final t = v?.trim() ?? '';
                if (t.isEmpty) return null;
                return RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(t)
                    ? null
                    : 'Enter a valid email';
              },
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String?>(
              initialValue: _category,
              decoration: const InputDecoration(labelText: 'Category', border: OutlineInputBorder()),
              items: [
                const DropdownMenuItem(value: null, child: Text('None')),
                for (final c in personCategories) DropdownMenuItem(value: c, child: Text(c)),
              ],
              onChanged: (v) => setState(() => _category = v),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _howMet,
              textCapitalization: TextCapitalization.sentences,
              decoration:
                  const InputDecoration(labelText: 'How you met', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _notes,
              maxLines: 3,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Notes', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 24),
            Text('Follow-up preferences', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            DropdownButtonFormField<int?>(
              initialValue: _frequency,
              decoration: const InputDecoration(
                  labelText: 'Contact frequency', border: OutlineInputBorder()),
              items: [
                for (final e in _frequencies.entries)
                  DropdownMenuItem(value: e.key, child: Text(e.value)),
                if (_frequency != null && !_frequencies.containsKey(_frequency))
                  DropdownMenuItem(value: _frequency, child: Text('Every $_frequency days')),
              ],
              onChanged: (v) => setState(() => _frequency = v),
            ),
            const SizedBox(height: 12),
            const Text('Preferred days'),
            const SizedBox(height: 4),
            Wrap(
              spacing: 6,
              children: [
                for (var i = 1; i <= 7; i++)
                  FilterChip(
                    label: Text(_weekdayLabels[i - 1]),
                    selected: _days.contains(i),
                    onSelected: (on) => setState(() => on ? _days.add(i) : _days.remove(i)),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.schedule),
              title: const Text('Preferred time'),
              subtitle: Text(_time ?? 'Any time (defaults to 10:00)'),
              trailing: _time == null
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.clear),
                      tooltip: 'Clear',
                      onPressed: () => setState(() => _time = null),
                    ),
              onTap: () async {
                final parsed = FollowUpScheduler.parseTime(_time);
                final t = await showTimePicker(
                  context: context,
                  initialTime: parsed == null
                      ? const TimeOfDay(hour: FollowUpScheduler.defaultHour, minute: 0)
                      : TimeOfDay(hour: parsed.$1, minute: parsed.$2),
                );
                if (t != null) {
                  setState(() => _time = FollowUpScheduler.formatTime(t.hour, t.minute));
                }
              },
            ),
          ],
        ),
      ),
    );
  }
}

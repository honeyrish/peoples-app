import 'dart:io';

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../data/repositories.dart';
import '../models/person.dart';
import '../services/call_history.dart' show phoneKey;
import '../services/follow_up.dart';
import '../services/fuzzy.dart';
import '../widgets/common.dart';

const _frequencies = <int?, String>{
  null: 'No regular follow-up',
  3: 'Every 3 days',
  7: 'Weekly',
  14: 'Every 2 weeks',
  30: 'Monthly',
  90: 'Every 3 months',
};
/// Dropdown value meaning "let me type a value".
const _custom = -1;
const _customCategory = '__custom_category__';
const _weekdayLabels = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

/// Add (person == null) or edit a person. Pops with the person's id on save.
class PersonFormScreen extends StatefulWidget {
  final Person? person;

  /// Pre-filled name for a new person (e.g. from a shared chat).
  final String? initialName;
  const PersonFormScreen({super.key, this.person, this.initialName});

  @override
  State<PersonFormScreen> createState() => _PersonFormScreenState();
}

class _PersonFormScreenState extends State<PersonFormScreen> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.person?.name ?? widget.initialName);
  late final _phone = TextEditingController(text: widget.person?.phone);
  late final _email = TextEditingController(text: widget.person?.email);
  late final _howMet = TextEditingController(text: widget.person?.howMet);
  late final _notes = TextEditingController(text: widget.person?.notes);
  late String? _category = widget.person?.category;
  late int? _frequency = widget.person == null
      ? SettingsRepository.defaultFrequencyDays
      : widget.person!.contactFrequencyDays;
  late String? _photo = widget.person?.profileImagePath;
  List<String> _categories = personCategories;
  late final Set<int> _days = {...?widget.person?.preferredDays};
  late String? _time = widget.person?.preferredTime;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    const PeopleRepository().categories().then((c) {
      if (mounted) setState(() => _categories = c);
    });
  }

  /// Copies the chosen photo (downscaled) into the app's private storage.
  Future<void> _pickPhoto() async {
    final picked = await ImagePicker()
        .pickImage(source: ImageSource.gallery, maxWidth: 512, maxHeight: 512, imageQuality: 85);
    if (picked == null) return;
    final dir = Directory('${(await getApplicationDocumentsDirectory()).path}/photos');
    await dir.create(recursive: true);
    final dest = '${dir.path}/person_${DateTime.now().millisecondsSinceEpoch}.jpg';
    await File(picked.path).copy(dest);
    if (mounted) setState(() => _photo = dest);
  }

  Future<String?> _askText(String title, String label, {TextInputType? keyboard}) {
    final c = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: c,
          autofocus: true,
          keyboardType: keyboard,
          textCapitalization: TextCapitalization.words,
          decoration: InputDecoration(labelText: label),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text), child: const Text('OK')),
        ],
      ),
    ).whenComplete(() => Future.delayed(const Duration(seconds: 1), c.dispose));
  }

  Future<void> _chooseCustomCategory() async {
    final v = (await _askText('Custom category', 'Category name'))?.trim();
    if (v == null || v.isEmpty) return;
    final name = v.length > 30 ? v.substring(0, 30) : v;
    setState(() {
      _category = name;
      if (!_categories.contains(name)) _categories = [..._categories, name];
    });
  }

  Future<void> _chooseCustomFrequency() async {
    final v = await _askText('Custom interval', 'Every how many days?', keyboard: TextInputType.number);
    final days = int.tryParse(v?.trim() ?? '');
    if (days == null) return;
    if (days < 1 || days > 3650) {
      if (mounted) showSnack(context, 'Enter a number of days between 1 and 3650.');
      return;
    }
    setState(() => _frequency = days);
  }

  @override
  void dispose() {
    for (final c in [_name, _phone, _email, _howMet, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _trimOrNull(TextEditingController c) =>
      c.text.trim().isEmpty ? null : c.text.trim();

  /// For a new person who looks like someone already in the app, asks whether
  /// it's the same person. Returns false to stop saving (the existing person
  /// was opened instead).
  Future<bool> _confirmNotDuplicate() async {
    if (widget.person != null) return true;
    final dups = findDuplicates(_name.text, _trimOrNull(_phone), await const PeopleRepository().list());
    if (dups.isEmpty || !mounted) return true;
    final d = dups.first;
    final samePhone = d.phone != null && phoneKey(d.phone) == phoneKey(_trimOrNull(_phone));
    final choice = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.people_alt_outlined),
        title: Text('You already have ${d.name}'),
        content: Text(samePhone
            ? 'They have the same phone number. Is this the same person?'
            : 'Is this the same person?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('No, add new')),
          FilledButton(onPressed: () => Navigator.pop(ctx, false), child: Text('Yes, open ${d.name.split(' ').first}')),
        ],
      ),
    );
    if (choice == false && mounted) {
      Navigator.pop(context, d.id);
      return false;
    }
    return choice == true;
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    if (!await _confirmNotDuplicate()) return;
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
      profileImagePath: _photo,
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
            Center(
              child: Stack(clipBehavior: Clip.none, children: [
                ListenableBuilder(
                  listenable: _name,
                  builder: (context, _) => PersonAvatar(
                    Person(
                      name: _name.text.trim().isEmpty ? '?' : _name.text.trim(),
                      profileImagePath: _photo,
                      createdAt: DateTime(2000),
                      updatedAt: DateTime(2000),
                    ),
                    radius: 40,
                  ),
                ),
                Positioned(
                  right: -4,
                  bottom: -4,
                  child: IconButton.filledTonal(
                    tooltip: _photo == null ? 'Add photo' : 'Change photo',
                    icon: const Icon(Icons.photo_camera, size: 18),
                    onPressed: _pickPhoto,
                  ),
                ),
              ]),
            ),
            if (_photo != null)
              Center(
                child: TextButton(
                  onPressed: () => setState(() => _photo = null),
                  child: const Text('Remove photo'),
                ),
              ),
            const SizedBox(height: 12),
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
              key: ValueKey('cat:$_category:${_categories.length}'),
              initialValue: _category,
              decoration: const InputDecoration(labelText: 'Category', border: OutlineInputBorder()),
              items: [
                const DropdownMenuItem(value: null, child: Text('None')),
                for (final c in {..._categories, if (_category != null) _category!})
                  DropdownMenuItem(value: c, child: Text(c)),
                const DropdownMenuItem(value: _customCategory, child: Text('Custom…')),
              ],
              onChanged: (v) {
                if (v == _customCategory) {
                  _chooseCustomCategory();
                } else {
                  setState(() => _category = v);
                }
              },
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
              key: ValueKey('freq:$_frequency'),
              initialValue: _frequency,
              decoration: const InputDecoration(
                  labelText: 'Contact frequency', border: OutlineInputBorder()),
              items: [
                for (final e in _frequencies.entries)
                  DropdownMenuItem(value: e.key, child: Text(e.value)),
                if (_frequency != null && !_frequencies.containsKey(_frequency))
                  DropdownMenuItem(value: _frequency, child: Text('Every $_frequency days')),
                const DropdownMenuItem(value: _custom, child: Text('Custom…')),
              ],
              onChanged: (v) {
                if (v == _custom) {
                  _chooseCustomFrequency();
                } else {
                  setState(() => _frequency = v);
                }
              },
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

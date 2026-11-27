import 'package:material_ui/material_ui.dart';

import '../data/repositories.dart';
import '../models/person.dart';
import '../models/records.dart';
import '../widgets/common.dart';
import '../widgets/quick_dialogs.dart';

/// Add (commitment == null) or edit a promise.
class CommitmentFormScreen extends StatefulWidget {
  final Commitment? commitment;

  /// Preselected person when adding.
  final Person? person;

  const CommitmentFormScreen({super.key, this.commitment, this.person});

  @override
  State<CommitmentFormScreen> createState() => _CommitmentFormScreenState();
}

class _CommitmentFormScreenState extends State<CommitmentFormScreen> {
  final _form = GlobalKey<FormState>();
  late final _description = TextEditingController(text: widget.commitment?.description);
  late final _notes = TextEditingController(text: widget.commitment?.notes);
  late int? _personId = widget.commitment?.personId ?? widget.person?.id;
  late String? _personName = widget.commitment?.personName ?? widget.person?.name;
  late DateTime? _dueDate = widget.commitment?.dueDate;
  late bool _hasTime = _dueDate != null && (_dueDate!.hour != 0 || _dueDate!.minute != 0);
  late DateTime? _remindAt = widget.commitment?.remindAt;
  late String? _priority = widget.commitment?.priority;
  late String _status = widget.commitment?.status ?? CommitmentStatus.pending;
  bool _saving = false;

  bool get _editing => widget.commitment != null;

  @override
  void dispose() {
    _description.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _choosePerson() async {
    final p = await pickPerson(context);
    if (p != null) {
      setState(() {
        _personId = p.id;
        _personName = p.name;
      });
    }
  }

  Future<void> _chooseDate() async {
    final d = await pickDate(context, initial: _dueDate);
    if (d == null) return;
    setState(() {
      final old = _dueDate;
      _dueDate = _hasTime && old != null
          ? DateTime(d.year, d.month, d.day, old.hour, old.minute)
          : DateTime(d.year, d.month, d.day);
    });
  }

  Future<void> _chooseTime() async {
    final base = _dueDate ?? DateTime.now();
    final t = await showTimePicker(
      context: context,
      initialTime: _hasTime ? TimeOfDay.fromDateTime(base) : const TimeOfDay(hour: 9, minute: 0),
    );
    if (t == null) return;
    setState(() {
      _hasTime = true;
      _dueDate = DateTime(base.year, base.month, base.day, t.hour, t.minute);
    });
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    if (_personId == null) {
      showSnack(context, 'Choose who this promise is for.');
      return;
    }
    setState(() => _saving = true);
    final now = DateTime.now();
    final old = widget.commitment;
    final notes = _notes.text.trim();
    final c = Commitment(
      id: old?.id,
      personId: _personId!,
      conversationId: old?.conversationId,
      description: _description.text.trim(),
      dueDate: _dueDate,
      status: _status,
      priority: _priority,
      notes: notes.isEmpty ? null : notes,
      remindAt: _remindAt,
      source: old?.source ?? RecordSource.manual,
      completedAt: _status == CommitmentStatus.completed ? (old?.completedAt ?? now) : null,
      createdAt: old?.createdAt ?? now,
      updatedAt: now,
    );
    const repo = CommitmentRepository();
    if (_editing) {
      await repo.update(c);
    } else {
      await repo.insert(c);
    }
    if (mounted) Navigator.pop(context, true);
  }

  Future<void> _delete() async {
    if (!await confirm(context, 'Delete promise?', widget.commitment!.description)) return;
    await const CommitmentRepository().delete(widget.commitment!.id!);
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_editing ? 'Edit promise' : 'New promise'),
        actions: [
          if (_editing)
            IconButton(icon: const Icon(Icons.delete_outline), tooltip: 'Delete', onPressed: _delete),
          TextButton(onPressed: _saving ? null : _save, child: const Text('Save')),
        ],
      ),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.person_outline),
              title: Text(_personName ?? 'Choose person *'),
              subtitle: const Text('Who is this promise for?'),
              trailing: widget.person == null ? const Icon(Icons.chevron_right) : null,
              onTap: widget.person == null ? _choosePerson : null,
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: _description,
              autofocus: !_editing,
              maxLines: 2,
              minLines: 1,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                  labelText: 'What did you promise? *', border: OutlineInputBorder()),
              validator: (v) => (v == null || v.trim().isEmpty) ? 'Required' : null,
            ),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.event),
                  label: Text(_dueDate == null ? 'Due date' : formatDate(_dueDate)),
                  onPressed: _chooseDate,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.schedule),
                  label: Text(_hasTime && _dueDate != null
                      ? TimeOfDay.fromDateTime(_dueDate!).format(context)
                      : 'Time'),
                  onPressed: _chooseTime,
                ),
              ),
              if (_dueDate != null)
                IconButton(
                  tooltip: 'Clear due date',
                  icon: const Icon(Icons.clear),
                  onPressed: () => setState(() {
                    _dueDate = null;
                    _hasTime = false;
                  }),
                ),
            ]),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.notifications_active_outlined),
              title: const Text('Remind me'),
              subtitle: Text(_remindAt != null
                  ? formatDateTime(_remindAt)
                  : _dueDate == null
                      ? 'No reminder (set a due date or a reminder time)'
                      : 'At the due time'),
              trailing: _remindAt == null
                  ? null
                  : IconButton(
                      tooltip: 'Remove reminder time',
                      icon: const Icon(Icons.clear),
                      onPressed: () => setState(() => _remindAt = null),
                    ),
              onTap: () async {
                final at = await pickDateTime(context, initial: _remindAt ?? _dueDate);
                if (at == null) return;
                if (!at.isAfter(DateTime.now())) {
                  if (context.mounted) showSnack(context, 'Choose a time in the future.');
                  return;
                }
                setState(() => _remindAt = at);
              },
            ),
            const SizedBox(height: 8),
            const Text('Priority'),
            const SizedBox(height: 4),
            Wrap(spacing: 8, children: [
              for (final p in [null, ...commitmentPriorities])
                ChoiceChip(
                  label: Text(p ?? 'None'),
                  selected: _priority == p,
                  onSelected: (_) => setState(() => _priority = p),
                ),
            ]),
            if (_editing) ...[
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                initialValue: _status,
                decoration: const InputDecoration(labelText: 'Status', border: OutlineInputBorder()),
                items: [
                  for (final s in CommitmentStatus.all)
                    DropdownMenuItem(value: s, child: Text(s[0].toUpperCase() + s.substring(1))),
                ],
                onChanged: (v) => setState(() => _status = v ?? _status),
              ),
            ],
            const SizedBox(height: 16),
            TextFormField(
              controller: _notes,
              maxLines: 4,
              minLines: 2,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Notes', border: OutlineInputBorder()),
            ),
            if (widget.commitment?.source == RecordSource.ai)
              const Padding(
                padding: EdgeInsets.only(top: 12),
                child: Text('Created from an AI-analysed conversation note.'),
              ),
          ],
        ),
      ),
    );
  }
}

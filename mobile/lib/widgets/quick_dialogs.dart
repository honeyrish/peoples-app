import 'package:material_ui/material_ui.dart';

import '../data/repositories.dart';
import '../models/person.dart';
import '../models/records.dart';
import '../screens/commitment_form_screen.dart';
import '../services/recent_people.dart';
import 'common.dart';

/// Bottom sheet that lets the user pick a person. Returns null if dismissed.
Future<Person?> pickPerson(BuildContext context, {String title = 'Choose a person'}) async {
  final all = await const PeopleRepository().list();
  // The people you picked most recently come first.
  final recent = await RecentPeople.ids();
  final people = [
    for (final id in recent) ...all.where((p) => p.id == id),
    ...all.where((p) => !recent.contains(p.id)),
  ];
  if (!context.mounted) return null;
  if (people.isEmpty) {
    showSnack(context, 'Add a person first.');
    return null;
  }
  return showModalBottomSheet<Person>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.6,
      builder: (ctx, controller) => ListView(
        controller: controller,
        children: [
          ListTile(title: Text(title)),
          for (final p in people)
            ListTile(
              leading: PersonAvatar(p),
              title: Text(p.name),
              subtitle: recent.contains(p.id)
                  ? Text(p.category == null ? 'Recent' : 'Recent · ${p.category}')
                  : (p.category == null ? null : Text(p.category!)),
              onTap: () => Navigator.pop(ctx, p),
            ),
        ],
      ),
    ),
  );
}

Future<DateTime?> pickDate(BuildContext context, {DateTime? initial}) {
  final now = DateTime.now();
  return showDatePicker(
    context: context,
    initialDate: initial ?? now,
    firstDate: DateTime(now.year - 5),
    lastDate: DateTime(now.year + 10),
  );
}

/// A date, then a time of day. Null if either is cancelled.
Future<DateTime?> pickDateTime(BuildContext context, {DateTime? initial}) async {
  final d = await pickDate(context, initial: initial);
  if (d == null || !context.mounted) return null;
  final t = await showTimePicker(
    context: context,
    initialTime: initial == null ? const TimeOfDay(hour: 9, minute: 0) : TimeOfDay.fromDateTime(initial),
  );
  if (t == null) return null;
  return DateTime(d.year, d.month, d.day, t.hour, t.minute);
}

/// Opens the full promise form. [person] preselects who it is for.
Future<void> showAddCommitmentDialog(BuildContext context, Person? person) =>
    Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => CommitmentFormScreen(person: person)),
    );

Future<void> openCommitment(BuildContext context, Commitment c) => Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => CommitmentFormScreen(commitment: c)),
    );

/// Add ([existing] == null) or edit a memory.
Future<void> showAddMemoryDialog(BuildContext context, Person person, {Memory? existing}) async {
  final text = TextEditingController(text: existing?.content);
  var important = existing?.isImportant ?? false;
  String? category = existing?.category;
  final saved = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => AlertDialog(
        title: Text(existing == null ? 'Remember about ${person.name}' : 'Edit memory'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: text,
              autofocus: true,
              maxLines: 3,
              minLines: 1,
              decoration: const InputDecoration(labelText: 'e.g. Learning Kotlin'),
              textCapitalization: TextCapitalization.sentences,
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String?>(
              initialValue: memoryCategories.contains(category) ? category : null,
              decoration: const InputDecoration(labelText: 'Category'),
              items: [
                const DropdownMenuItem(value: null, child: Text('None')),
                for (final c in memoryCategories) DropdownMenuItem(value: c, child: Text(c)),
              ],
              onChanged: (v) => setState(() => category = v),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: important,
              onChanged: (v) => setState(() => important = v ?? false),
              title: const Text('Mark as important'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              if (text.text.trim().isNotEmpty) Navigator.pop(ctx, true);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    ),
  );
  if (saved == true) {
    final now = DateTime.now();
    final memory = Memory(
      id: existing?.id,
      personId: person.id!,
      conversationId: existing?.conversationId,
      content: text.text.trim(),
      category: category,
      importance: important ? 1 : 0,
      source: existing?.source ?? RecordSource.manual,
      createdAt: existing?.createdAt ?? now,
      updatedAt: now,
    );
    const repo = MemoryRepository();
    if (existing == null) {
      await repo.insert(memory);
    } else {
      await repo.update(memory);
    }
  }
  text.dispose();
}

/// Add ([existing] == null) or edit an important date for [personId].
Future<void> showImportantDateDialog(BuildContext context, int personId,
    {ImportantDate? existing}) async {
  final title = TextEditingController(text: existing?.title);
  final notes = TextEditingController(text: existing?.notes);
  DateTime? date = existing?.date;
  String type = existing?.eventType ?? 'birthday';
  bool recurring = existing?.recurring ?? true;
  int? remindDays = existing?.remindDaysBefore; // null = Settings default

  final action = await showDialog<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => AlertDialog(
        title: Text(existing == null ? 'Add important date' : 'Edit important date'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            DropdownButtonFormField<String>(
              initialValue: importantDateTypes.contains(type) ? type : 'other',
              decoration: const InputDecoration(labelText: 'Type'),
              items: [
                for (final t in importantDateTypes)
                  DropdownMenuItem(value: t, child: Text(t[0].toUpperCase() + t.substring(1))),
              ],
              onChanged: (v) => setState(() {
                type = v ?? type;
                recurring = type == 'birthday' || type == 'anniversary';
              }),
            ),
            TextField(
              controller: title,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Title (e.g. Birthday, Google interview)'),
            ),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(child: Text(date == null ? 'No date set' : formatDate(date))),
              TextButton(
                onPressed: () async {
                  final d = await pickDate(ctx, initial: date);
                  if (d != null) setState(() => date = d);
                },
                child: const Text('Pick date'),
              ),
            ]),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Repeats every year'),
              value: recurring,
              onChanged: (v) => setState(() => recurring = v),
            ),
            DropdownButtonFormField<int?>(
              initialValue: remindDays,
              decoration: const InputDecoration(labelText: 'Reminder'),
              items: const [
                DropdownMenuItem(value: null, child: Text('Default (from Settings)')),
                DropdownMenuItem(value: 0, child: Text('Only on the day')),
                DropdownMenuItem(value: 1, child: Text('Also 1 day before')),
                DropdownMenuItem(value: 3, child: Text('Also 3 days before')),
                DropdownMenuItem(value: 7, child: Text('Also 1 week before')),
                DropdownMenuItem(value: 14, child: Text('Also 2 weeks before')),
              ],
              onChanged: (v) => setState(() => remindDays = v),
            ),
            TextField(
              controller: notes,
              maxLines: 2,
              decoration: const InputDecoration(labelText: 'Notes'),
            ),
          ]),
        ),
        actions: [
          if (existing != null)
            TextButton(onPressed: () => Navigator.pop(ctx, 'delete'), child: const Text('Delete')),
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              if (date == null) {
                showSnack(ctx, 'Pick a date.');
              } else {
                Navigator.pop(ctx, 'save');
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    ),
  );

  const repo = ImportantDateRepository();
  if (action == 'delete' && existing != null) {
    await repo.delete(existing.id!);
  } else if (action == 'save' && date != null) {
    final now = DateTime.now();
    final t = title.text.trim();
    final n = notes.text.trim();
    final record = ImportantDate(
      id: existing?.id,
      personId: personId,
      title: t.isEmpty ? type[0].toUpperCase() + type.substring(1) : t,
      date: date!,
      eventType: type,
      notes: n.isEmpty ? null : n,
      recurring: recurring,
      remindDaysBefore: remindDays,
      createdAt: existing?.createdAt ?? now,
      updatedAt: now,
    );
    if (existing == null) {
      await repo.insert(record);
    } else {
      await repo.update(record);
    }
  }
  title.dispose();
  notes.dispose();
}

const memoryCategories = [
  'interest',
  'hobby',
  'activity',
  'milestone',
  'preference',
  'work',
  'education',
  'other',
];

/// A commitment row with complete / snooze / reschedule / cancel / delete.
class CommitmentTile extends StatelessWidget {
  final Commitment commitment;
  final bool showPerson;
  final VoidCallback? onOpenPerson;
  const CommitmentTile(this.commitment,
      {super.key, this.showPerson = true, this.onOpenPerson});

  @override
  Widget build(BuildContext context) {
    const repo = CommitmentRepository();
    final c = commitment;
    final scheme = Theme.of(context).colorScheme;
    final overdue = c.isOverdue(DateTime.now());
    final parts = <String>[
      if (showPerson && c.personName != null) c.personName!,
      if (c.dueDate != null) (overdue ? 'Overdue · ' : 'Due ') + relativeDay(c.dueDate!),
      if (c.status == CommitmentStatus.snoozed) 'Snoozed',
      if (c.status == CommitmentStatus.completed) 'Done ${formatDate(c.completedAt)}',
      if (c.status == CommitmentStatus.cancelled) 'Cancelled',
    ];
    return ListTile(
      onTap: () => openCommitment(context, c),
      leading: Checkbox(
        value: c.status == CommitmentStatus.completed,
        onChanged: c.status == CommitmentStatus.cancelled
            ? null
            : (v) => repo.setStatus(
                c, v == true ? CommitmentStatus.completed : CommitmentStatus.pending),
      ),
      title: Text(
        c.description,
        style: c.isOpen ? null : const TextStyle(decoration: TextDecoration.lineThrough),
      ),
      subtitle: parts.isEmpty
          ? null
          : Text(parts.join(' · '), style: overdue ? TextStyle(color: scheme.error) : null),
      trailing: PopupMenuButton<String>(
        onSelected: (action) async {
          switch (action) {
            case 'person':
              onOpenPerson?.call();
            case 'snooze':
              await repo.reschedule(c, c.snoozedDueDate(DateTime.now()), snooze: true);
            case 'reschedule':
              final d = await pickDate(context, initial: c.dueDate);
              if (d != null) await repo.reschedule(c, d);
            case 'cancel':
              await repo.setStatus(c, CommitmentStatus.cancelled);
            case 'delete':
              if (await confirm(context, 'Delete promise?', c.description)) {
                await repo.delete(c.id!);
              }
          }
        },
        itemBuilder: (_) => [
          if (onOpenPerson != null)
            const PopupMenuItem(value: 'person', child: Text('Open person')),
          if (c.isOpen) const PopupMenuItem(value: 'snooze', child: Text('Snooze 1 day')),
          const PopupMenuItem(value: 'reschedule', child: Text('Reschedule…')),
          if (c.isOpen) const PopupMenuItem(value: 'cancel', child: Text('Cancel promise')),
          const PopupMenuItem(value: 'delete', child: Text('Delete')),
        ],
      ),
    );
  }
}

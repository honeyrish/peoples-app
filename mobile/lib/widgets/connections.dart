import 'package:material_ui/material_ui.dart';

import '../data/repositories.dart';
import '../models/person.dart';
import '../models/records.dart';
import 'common.dart';
import 'quick_dialogs.dart';

/// "Priya is Rahul's sister": how [link] reads, whichever profile it's on.
String describeLink(PersonLink link, Map<int?, Person> people) {
  final a = people[link.personId]?.name.split(' ').first ?? 'Someone';
  final b = people[link.otherPersonId]?.name.split(' ').first ?? 'someone';
  final label = link.label.toLowerCase();
  if (label == 'introduced by') return '$a was introduced by $b';
  return "$b is $a's $label";
}

/// Links [person] to someone else ("Who knows whom"). Returns true if saved.
Future<bool> showAddConnection(BuildContext context, Person person) async {
  final other = await pickPerson(context, title: 'Who does ${person.name.split(' ').first} know?');
  if (other == null || !context.mounted) return false;
  if (other.id == person.id) {
    showSnack(context, 'Pick someone else.');
    return false;
  }
  final custom = TextEditingController();
  String? label;
  final saved = await showDialog<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => AlertDialog(
        title: Text('${other.name.split(' ').first} is ${person.name.split(' ').first}\'s…'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Wrap(spacing: 8, runSpacing: 4, children: [
              for (final l in linkLabels)
                ChoiceChip(
                  label: Text(l),
                  selected: label == l,
                  onSelected: (_) => setState(() {
                    label = l;
                    custom.clear();
                  }),
                ),
            ]),
            const SizedBox(height: 12),
            TextField(
              controller: custom,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Or type it (e.g. "Gym buddy")'),
              onChanged: (_) => setState(() => label = null),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              final v = custom.text.trim().isNotEmpty ? custom.text.trim() : label;
              if (v != null) Navigator.pop(ctx, v);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    ),
  );
  custom.dispose();
  if (saved == null) return false;
  await const PersonLinkRepository().insert(PersonLink(
    personId: person.id!,
    otherPersonId: other.id!,
    label: saved,
    createdAt: DateTime.now(),
  ));
  return true;
}

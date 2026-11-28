import 'package:material_ui/material_ui.dart';

import '../data/repositories.dart';
import '../services/reminder_planner.dart';
import 'send_message.dart';
import 'ui.dart';

/// "How did it go?" after an interview, exam, trip…: a drafted message you
/// can edit and send on WhatsApp or SMS.
Future<void> showCheckInSheet(BuildContext context, int importantDateId) async {
  final dates = await const ImportantDateRepository().all();
  final d = dates.where((d) => d.id == importantDateId).firstOrNull;
  if (d == null) return;
  final person = await const PeopleRepository().get(d.personId);
  if (person == null || !context.mounted) return;
  final first = person.name.split(' ').first;
  final text = TextEditingController(text: checkInMessage(d, first));
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.of(ctx).viewInsets.bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const IconBadge(Icons.waving_hand_rounded),
          const SizedBox(width: 12),
          Expanded(
            child: Text('Ask $first ${checkInPhrase(d)}',
                style: Theme.of(ctx).textTheme.titleMedium),
          ),
        ]),
        const SizedBox(height: 6),
        Text('${d.title} was on ${_day(d.date)}. A quick message shows you remembered.',
            style: Theme.of(ctx).textTheme.bodySmall),
        const SizedBox(height: 16),
        TextField(
          controller: text,
          minLines: 2,
          maxLines: 5,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(labelText: 'Message'),
        ),
        const SizedBox(height: 8),
        ListenableBuilder(
          listenable: text,
          builder: (_, _) => SendMessageButtons(person: person, text: text.text),
        ),
        if (person.phone == null)
          Text('Add a phone number to $first\'s profile to send it from here.',
              style: Theme.of(ctx).textTheme.bodySmall),
        const SizedBox(height: 4),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            icon: const Icon(Icons.check_rounded),
            label: const Text('I checked in'),
            onPressed: () async {
              await const PeopleRepository().markContacted(person, DateTime.now(),
                  note: 'Checked in about ${d.title}');
              if (ctx.mounted) Navigator.pop(ctx);
            },
          ),
        ),
      ]),
    ),
  );
  text.dispose();
}

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
String _day(DateTime d) => '${d.day} ${_months[d.month - 1]}';

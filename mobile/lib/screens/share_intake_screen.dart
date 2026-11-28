import 'package:material_ui/material_ui.dart';

import '../data/repositories.dart';
import '../models/person.dart';
import '../services/chat_import.dart';
import '../services/fuzzy.dart';
import '../widgets/common.dart';
import '../widgets/quick_dialogs.dart';
import '../widgets/ui.dart';
import 'add_conversation_screen.dart';
import 'person_form_screen.dart';

/// Something shared into the app from another app: a message, some text or
/// an exported WhatsApp chat. You pick who it's about; the AI then picks out
/// what's worth remembering, as with any note.
class ShareIntakeScreen extends StatefulWidget {
  final String text;
  final String? fileName;
  final String? subject;
  const ShareIntakeScreen({super.key, required this.text, this.fileName, this.subject});

  @override
  State<ShareIntakeScreen> createState() => _ShareIntakeScreenState();
}

class _ShareIntakeScreenState extends State<ShareIntakeScreen> {
  late final ParsedChat? _chat = parseWhatsAppChat(widget.text);
  Person? _person;
  String? _suggestedName;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _guessPerson();
  }

  /// The chat's name (from the file), or a person named in the text.
  Future<void> _guessPerson() async {
    final people = await const PeopleRepository().list();
    Person? match;
    String? name = chatNameFromFile(widget.fileName);
    final chat = _chat;
    if (name == null && chat != null && chat.participants.length == 2) {
      // Two people: you and them. Prefer the one already in the app.
      for (final p in chat.participants) {
        final found = fuzzyFilterPeople(p, people);
        if (found.isNotEmpty) {
          name = p;
          break;
        }
      }
    }
    if (name != null) {
      final found = fuzzyFilterPeople(name, people);
      if (found.isNotEmpty) match = found.first;
    } else {
      // Plain text: someone you track whose full name (or unique first name) appears.
      final words = nameTokens(widget.text).toSet();
      final text = ' ${nameTokens(widget.text).join(' ')} ';
      final hits = people.where((p) {
        final t = nameTokens(p.name);
        if (t.isEmpty) return false;
        return (t.length > 1 && text.contains(' ${t.join(' ')} ')) ||
            (t.first.length >= 3 && words.contains(t.first));
      }).toList();
      if (hits.length == 1) match = hits.first;
    }
    if (!mounted) return;
    setState(() {
      _person = match;
      _suggestedName = match == null ? name : null;
      _loading = false;
    });
  }

  Future<void> _choose() async {
    final p = await pickPerson(context, title: 'Who is this about?');
    if (p != null) setState(() => _person = p);
  }

  Future<void> _addNew() async {
    final id = await Navigator.push<int>(
      context,
      MaterialPageRoute(builder: (_) => PersonFormScreen(initialName: _suggestedName)),
    );
    if (id == null) return;
    final p = await const PeopleRepository().get(id);
    if (p != null && mounted) setState(() => _person = p);
  }

  void _continue() {
    final person = _person;
    if (person == null) {
      showSnack(context, 'Choose who this is about first.');
      return;
    }
    final chat = _chat;
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (_) => AddConversationScreen(
          person: person,
          initialText: chat != null ? chat.toNote() : widget.text.trim(),
          initialTitle: chat != null ? 'WhatsApp chat' : widget.subject,
          initialDate: chat?.lastDate,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final chat = _chat;
    final preview = chat != null ? chat.toNote(maxChars: 600) : widget.text.trim();
    return Scaffold(
      appBar: AppBar(title: Text(chat != null ? 'Import a chat' : 'Save to People')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.only(bottom: 24),
              children: [
                Panel(
                  gradient: brandGradient(theme.colorScheme),
                  child: Row(children: [
                    Icon(chat != null ? Icons.forum_rounded : Icons.ios_share_rounded,
                        color: Colors.white, size: 30),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(
                          chat != null ? 'WhatsApp chat' : 'Shared text',
                          style: theme.textTheme.titleMedium?.copyWith(color: Colors.white),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          chat != null
                              ? '${chat.messages.length} messages · '
                                  '${formatDate(chat.firstDate!)} to ${formatDate(chat.lastDate!)}'
                              : 'The AI will pick out promises, dates and details.',
                          style: theme.textTheme.bodySmall
                              ?.copyWith(color: Colors.white.withValues(alpha: 0.9)),
                        ),
                      ]),
                    ),
                  ]),
                ),
                const SectionTitle('Who is it about?'),
                Panel(
                  onTap: _choose,
                  child: Row(children: [
                    if (_person != null) PersonAvatar(_person!) else const IconBadge(Icons.person_search_rounded),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(_person?.name ?? 'Choose a person', style: theme.textTheme.titleSmall),
                        Text(
                          _person != null
                              ? 'Tap to change'
                              : (_suggestedName != null
                                  ? '"$_suggestedName" isn\'t in the app yet'
                                  : 'Pick from your people'),
                          style: theme.textTheme.bodySmall,
                        ),
                      ]),
                    ),
                    const Icon(Icons.chevron_right_rounded),
                  ]),
                ),
                if (_person == null)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        icon: const Icon(Icons.person_add_alt_1_rounded),
                        label: Text(_suggestedName != null ? 'Add $_suggestedName' : 'Add a new person'),
                        onPressed: _addNew,
                      ),
                    ),
                  ),
                SectionTitle(chat != null ? 'Latest messages' : 'What was shared',
                    subtitle: chat != null
                        ? 'The most recent part of the chat goes to the AI (about 7,000 characters).'
                        : null),
                Panel(
                  child: Text(
                    preview.length > 600 ? '…${preview.substring(preview.length - 600)}' : preview,
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                  child: FilledButton.icon(
                    icon: const Icon(Icons.arrow_forward_rounded),
                    label: const Text('Continue'),
                    onPressed: _continue,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
                  child: Text(
                    'Next you can edit the note, then let the AI suggest what to save. '
                    'Nothing is saved until you confirm.',
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              ],
            ),
    );
  }
}

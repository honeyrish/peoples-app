import 'package:material_ui/material_ui.dart';

import '../data/repositories.dart';
import '../models/person.dart';
import '../models/records.dart';
import '../services/ai_api.dart';
import '../widgets/common.dart';
import '../widgets/quick_dialogs.dart';
import '../widgets/call_recording_button.dart';
import '../widgets/scan_photo_button.dart';
import '../widgets/tips.dart';
import '../widgets/voice_note_button.dart';
import 'ai_review_screen.dart';

class AddConversationScreen extends StatefulWidget {
  final Person person;
  const AddConversationScreen({super.key, required this.person});

  @override
  State<AddConversationScreen> createState() => _AddConversationScreenState();
}

class _AddConversationScreenState extends State<AddConversationScreen> {
  final _note = TextEditingController();
  final _title = TextEditingController();
  DateTime _date = DateTime.now();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => showTipOnce(context, Tip.note));
  }

  @override
  void dispose() {
    _note.dispose();
    _title.dispose();
    super.dispose();
  }

  Conversation _draft() {
    final now = DateTime.now();
    return Conversation(
      personId: widget.person.id!,
      conversationDate: _date,
      rawNote: _note.text.trim(),
      title: _title.text.trim().isEmpty ? null : _title.text.trim(),
      createdAt: now,
      updatedAt: now,
    );
  }

  bool _hasNote() {
    if (_note.text.trim().isNotEmpty) return true;
    showSnack(context, 'Write a note first.');
    return false;
  }

  Future<void> _saveManually() async {
    if (!_hasNote()) return;
    setState(() => _busy = true);
    await const ConversationRepository()
        .saveConfirmed(person: widget.person, conversation: _draft());
    if (mounted) Navigator.pop(context);
  }

  Future<void> _analyze() async {
    if (!_hasNote()) return;
    setState(() => _busy = true);
    try {
      final result = await AiApi().extract(
        note: _note.text.trim(),
        referenceDate: _date,
        personName: widget.person.name,
        knownPeople: await const PeopleRepository().list(),
      );
      if (!mounted) return;
      final saved = await Navigator.push<bool>(
        context,
        MaterialPageRoute(
          builder: (_) => AiReviewScreen(
              person: widget.person, conversation: _draft(), result: result),
        ),
      );
      if (saved == true && mounted) Navigator.pop(context);
    } on ApiException catch (e) {
      if (mounted) showSnack(context, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Note · ${widget.person.name}')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.calendar_today),
            title: const Text('When'),
            subtitle: Text(formatDateTime(_date)),
            onTap: () async {
              final d = await pickDateTime(context, initial: _date);
              if (d != null) setState(() => _date = d);
            },
          ),
          TextField(
            controller: _title,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Title (optional)',
              hintText: 'e.g. Lunch at the canteen',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _note,
            minLines: 6,
            maxLines: 14,
            maxLength: 8000,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              border: OutlineInputBorder(),
              hintText: 'e.g. Met Rahul today. He is learning Kotlin and preparing for a '
                  'hackathon next month. I promised to send him Android resources tomorrow.',
            ),
          ),
          if (!_busy)
            VoiceNoteButton(
              personName: widget.person.name,
              onText: (text) {
                // Append, so you can record in several parts or add to typed text.
                final current = _note.text.trimRight();
                _note.text = current.isEmpty ? text : '$current $text';
                _note.selection = TextSelection.collapsed(offset: _note.text.length);
              },
            ),
          if (!_busy) ...[
            const SizedBox(height: 8),
            ScanPhotoButton(
              onText: (text) {
                final current = _note.text.trimRight();
                _note.text = current.isEmpty ? text : '$current\n\n$text';
                _note.selection = TextSelection.collapsed(offset: _note.text.length);
              },
            ),
            const SizedBox(height: 8),
            CallRecordingButton(
              personName: widget.person.name,
              onText: (text) {
                final current = _note.text.trimRight();
                _note.text = current.isEmpty ? text : '$current\n\n$text';
                _note.selection = TextSelection.collapsed(offset: _note.text.length);
                // Go straight to the AI: it finds promises and dates in the call,
                // which become reminders once you confirm them.
                _analyze();
              },
            ),
          ],
          const SizedBox(height: 16),
          if (_busy)
            const Center(child: CircularProgressIndicator())
          else ...[
            FilledButton.icon(
              icon: const Icon(Icons.auto_awesome),
              label: const Text('Analyze with AI'),
              onPressed: _analyze,
            ),
            const SizedBox(height: 8),
            OutlinedButton(onPressed: _saveManually, child: const Text('Save without AI')),
            const SizedBox(height: 8),
            Text(
              'AI analysis, voice notes and call recordings are sent to your backend for '
              'processing; voice notes are deleted from the phone afterwards, and the '
              'backend keeps nothing. '
              'Nothing is saved until you review and confirm the suggestions.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ],
      ),
    );
  }
}

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../services/ai_api.dart';
import 'common.dart';
import 'voice_note_button.dart';

/// Turns a phone-call recording into text. Android doesn't let apps record
/// calls themselves, but many phones' built-in dialers save recordings
/// (usually in a "Call recordings" or "Recordings" folder); pick one here.
/// The file is uploaded to your backend for transcription and isn't kept.
class CallRecordingButton extends StatefulWidget {
  final String personName;

  /// Called with the transcript, already labelled as a call.
  final ValueChanged<String> onText;

  const CallRecordingButton({super.key, required this.personName, required this.onText});

  /// What Groq Whisper accepts.
  static const formats = {'flac', 'mp3', 'mp4', 'mpeg', 'mpga', 'm4a', 'ogg', 'wav', 'webm'};
  static const maxBytes = 25 * 1024 * 1024;

  /// The transcript has no speaker labels, so tell the AI (and the user) what
  /// it is.
  static String label(String personName, String transcript) =>
      'Phone call with $personName (automatic transcript, speakers not labelled): $transcript';

  /// With best-guess speaker turns: "You: ..." / "Priya: ..." lines.
  static String labelled(String personName, List<(bool, String)> turns) {
    final first = personName.split(' ').first;
    final lines = [for (final (isUser, text) in turns) '${isUser ? 'You' : first}: $text'];
    return "Phone call with $personName (automatic transcript; speaker labels are the AI's "
        'best guess):\n${lines.join('\n')}';
  }

  @override
  State<CallRecordingButton> createState() => _CallRecordingButtonState();
}

class _CallRecordingButtonState extends State<CallRecordingButton> {
  bool _busy = false;

  Future<void> _pick() async {
    final files = await FilePicker.pickFiles(type: FileType.audio, dialogTitle: 'Choose a call recording');
    if (files.isEmpty || !mounted) return;
    final file = files.first;
    final ext = file.name.contains('.') ? file.name.split('.').last.toLowerCase() : '';
    if (!CallRecordingButton.formats.contains(ext)) {
      showSnack(context, "'.$ext' recordings can't be transcribed. Use m4a, mp3, wav, ogg, "
          'flac or webm (in your phone\'s recorder settings, if it has the option).');
      return;
    }
    if ((await file.length() ?? 0) > CallRecordingButton.maxBytes) {
      if (mounted) showSnack(context, 'That recording is larger than 25 MB. Try a shorter call.');
      return;
    }
    setState(() => _busy = true);
    try {
      final bytes = await file.readAsBytes();
      final text = await AiApi().transcribe(
        audio: bytes,
        filename: 'call.$ext',
        hint: await contactNameHint(widget.personName),
        language: await voiceLanguage(),
        timeout: const Duration(minutes: 5),
      );
      if (text.trim().isEmpty) throw ApiException('No speech was found in that recording.');
      // Who said what matters for promises; fall back to the plain transcript
      // if labelling fails or isn't faithful.
      List<(bool, String)>? turns;
      try {
        turns = await AiApi().labelSpeakers(text.trim(), widget.personName);
      } on ApiException {
        turns = null;
      }
      widget.onText(turns == null || turns.isEmpty
          ? CallRecordingButton.label(widget.personName, text.trim())
          : CallRecordingButton.labelled(widget.personName, turns));
    } on ApiException catch (e) {
      if (mounted) showSnack(context, e.message);
    } catch (e) {
      if (mounted) showSnack(context, 'Could not read that recording: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_busy) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 8),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
          SizedBox(width: 12),
          Text('Transcribing the call…'),
        ]),
      );
    }
    return OutlinedButton.icon(
      icon: const Icon(Icons.phone_in_talk_outlined),
      label: const Text('Import a call recording'),
      onPressed: _pick,
    );
  }
}

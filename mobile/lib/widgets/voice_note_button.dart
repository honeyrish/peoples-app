import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:record/record.dart';

import '../data/repositories.dart';
import '../services/ai_api.dart';
import 'common.dart';

/// Speech language from Settings: null lets the model detect it (works for
/// English, Hindi and mixed speech); 'en' or 'hi' forces one.
Future<String?> voiceLanguage() async {
  final v = await const SettingsRepository().get('voice_language');
  return (v == 'en' || v == 'hi') ? v : null;
}

/// Contact names for the speech model, so it spells them the way the user
/// does. [personName] comes first.
Future<String> contactNameHint(String? personName) async {
  final names = [
    if (personName != null) personName,
    for (final p in await const PeopleRepository().list())
      if (p.name != personName) p.name,
  ];
  final hint = names.join(', ');
  return hint.length > 480 ? hint.substring(0, 480) : hint;
}

/// Record a voice note and turn it into text. The recording is uploaded to
/// your backend for transcription (only when you stop recording) and is
/// deleted from the phone afterwards.
class VoiceNoteButton extends StatefulWidget {
  /// Called with the transcript; the caller decides where it goes.
  final ValueChanged<String> onText;

  /// Spelled first in the hint so this person's name comes out right.
  final String? personName;

  /// Called with the recording when there's no connection, so it can be
  /// kept and transcribed later. The file is deleted after this returns.
  final Future<void> Function(String audioPath)? onOffline;

  /// Start recording as soon as the button appears (after-call note, quick tile).
  final bool autoStart;

  const VoiceNoteButton(
      {super.key, required this.onText, this.personName, this.onOffline, this.autoStart = false});

  /// Long notes are fine, but cap runaway recordings.
  static const maxDuration = Duration(minutes: 5);

  /// Loudest level (dBFS) a recording must reach to count as speech. Speech
  /// peaks well above this; a silent or dead microphone stays far below.
  /// Uploading silence would make Whisper invent text ("Thank you.").
  static const speechPeakDb = -45.0;

  /// Whether the recorded levels could contain speech. Some devices (and the
  /// emulator) report exactly 0.0 for every reading, which carries no level
  /// information: then we can't tell and let the backend decide, rather than
  /// wrongly rejecting every voice note on that phone.
  static bool hasSpeechLevel(List<double> levels) {
    final real = levels.where((l) => l != 0.0 && l.isFinite).toList();
    if (real.isEmpty) return true;
    return real.reduce((a, b) => a > b ? a : b) >= speechPeakDb;
  }

  @override
  State<VoiceNoteButton> createState() => _VoiceNoteButtonState();
}

enum _Phase { idle, recording, transcribing }

class _VoiceNoteButtonState extends State<VoiceNoteButton> {
  final _recorder = AudioRecorder();
  _Phase _phase = _Phase.idle;
  Duration _elapsed = Duration.zero;
  Timer? _ticker;
  String? _path;
  StreamSubscription<Amplitude>? _levels;
  final _readings = <double>[];

  @override
  void initState() {
    super.initState();
    if (widget.autoStart) WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _levels?.cancel();
    if (_phase == _Phase.recording) {
      // Leaving the screen discards an unfinished recording.
      _recorder.stop().then((p) => _delete(p));
    }
    _recorder.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    if (!await _recorder.hasPermission()) {
      if (mounted) showSnack(context, 'Allow microphone access to record voice notes.');
      return;
    }
    _path = '${Directory.systemTemp.path}/voice_note_${DateTime.now().millisecondsSinceEpoch}.m4a';
    // Speech only: 16 kHz mono AAC is small (~240 KB/min) and transcribes well.
    await _recorder.start(
      const RecordConfig(encoder: AudioEncoder.aacLc, sampleRate: 16000, numChannels: 1,
          bitRate: 32000),
      path: _path!,
    );
    _elapsed = Duration.zero;
    _readings.clear();
    _levels = _recorder
        .onAmplitudeChanged(const Duration(milliseconds: 200))
        .listen((a) => _readings.add(a.current));
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      setState(() => _elapsed += const Duration(seconds: 1));
      if (_elapsed >= VoiceNoteButton.maxDuration) _stop();
    });
    setState(() => _phase = _Phase.recording);
  }

  Future<void> _stop() async {
    _ticker?.cancel();
    await _levels?.cancel();
    final path = await _recorder.stop() ?? _path;
    setState(() => _phase = _Phase.transcribing);
    try {
      if (path == null) throw ApiException('Nothing was recorded.');
      final bytes = await File(path).readAsBytes();
      if (_elapsed < const Duration(seconds: 1) || bytes.length < 1000) {
        throw ApiException('That recording was too short. Hold on a little longer.');
      }
      if (!VoiceNoteButton.hasSpeechLevel(_readings)) {
        throw ApiException('No speech was detected — the microphone only heard silence. '
            'Check that the microphone is not muted and try again.');
      }
      final text = await AiApi().transcribe(
        audio: bytes,
        filename: 'note.m4a',
        hint: await contactNameHint(widget.personName),
        language: await voiceLanguage(),
      );
      if (text.trim().isEmpty) throw ApiException('No speech was detected. Try again.');
      widget.onText(text.trim());
    } on ApiException catch (e) {
      if (e.offline && path != null && widget.onOffline != null) {
        await widget.onOffline!(path);
      } else if (mounted) {
        showSnack(context, e.message);
      }
    } finally {
      await _delete(path);
      if (mounted) setState(() => _phase = _Phase.idle);
    }
  }

  Future<void> _cancel() async {
    _ticker?.cancel();
    await _levels?.cancel();
    await _delete(await _recorder.stop() ?? _path);
    setState(() => _phase = _Phase.idle);
  }

  Future<void> _delete(String? path) async {
    if (path == null) return;
    try {
      await File(path).delete();
    } on FileSystemException {
      // Already gone.
    }
  }

  String get _clock {
    final m = _elapsed.inMinutes;
    final s = (_elapsed.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    switch (_phase) {
      case _Phase.idle:
        return OutlinedButton.icon(
          icon: const Icon(Icons.mic_none),
          label: const Text('Record a voice note'),
          onPressed: _start,
        );
      case _Phase.recording:
        return Row(children: [
          Expanded(
            child: FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: scheme.error),
              icon: const Icon(Icons.stop),
              label: Text('Stop and transcribe  $_clock'),
              onPressed: _stop,
            ),
          ),
          const SizedBox(width: 8),
          IconButton(tooltip: 'Discard recording', icon: const Icon(Icons.close), onPressed: _cancel),
        ]);
      case _Phase.transcribing:
        return const Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
          SizedBox(width: 12),
          Text('Transcribing…'),
        ]);
    }
  }
}

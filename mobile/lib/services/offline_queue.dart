import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../data/repositories.dart';
import '../models/records.dart';
import 'ai_api.dart';
import 'notifications.dart';

/// Notes saved while offline. When the backend is reachable again, voice
/// clips are transcribed and notes analysed; you review the result before
/// anything is saved (Home > "Notes waiting").
class OfflineQueue {
  OfflineQueue._();
  static final instance = OfflineQueue._();

  /// Notification ids for "ready to review" (no reminder rows).
  static const notificationIdBase = 3000000;

  bool _running = false;
  Timer? _timer;

  /// Saves a typed note for later.
  Future<void> addNote({
    required int personId,
    required String note,
    String? title,
    required DateTime date,
  }) async {
    await const PendingNoteRepository().insert(PendingNote(
      personId: personId,
      title: title,
      rawNote: note,
      conversationDate: date,
      createdAt: DateTime.now(),
    ));
    start();
  }

  /// Keeps a voice recording to transcribe later. The file is moved out of the
  /// temp folder so the system doesn't clear it.
  Future<void> addVoice({
    required int personId,
    required String audioPath,
    String typedSoFar = '',
    String? title,
    required DateTime date,
  }) async {
    final dir = Directory('${(await getApplicationSupportDirectory()).path}/pending_audio');
    await dir.create(recursive: true);
    final kept = '${dir.path}/${DateTime.now().millisecondsSinceEpoch}.m4a';
    await File(audioPath).copy(kept);
    await const PendingNoteRepository().insert(PendingNote(
      personId: personId,
      title: title,
      rawNote: typedSoFar,
      conversationDate: date,
      audioPath: kept,
      createdAt: DateTime.now(),
    ));
    start();
  }

  /// Retries waiting notes now and then while the app is open.
  void start() {
    _timer ??= Timer.periodic(const Duration(minutes: 1), (_) => process());
    unawaited(process());
  }

  /// Processes every waiting note. Stops at the first network failure (still
  /// offline), so notes stay in order.
  Future<void> process() async {
    if (_running) return;
    _running = true;
    try {
      final waiting =
          (await const PendingNoteRepository().all()).where((n) => n.status == PendingNote.waiting);
      if (waiting.isEmpty) {
        _timer?.cancel();
        _timer = null;
        return;
      }
      for (final n in waiting) {
        if (!await _processOne(n)) break;
      }
    } catch (e) {
      debugPrint('Offline queue failed: $e');
    } finally {
      _running = false;
    }
  }

  /// Returns false when the backend couldn't be reached (try again later).
  Future<bool> _processOne(PendingNote n) async {
    const repo = PendingNoteRepository();
    final api = AiApi();
    final person = await const PeopleRepository().get(n.personId);
    if (person == null) {
      await repo.delete(n.id!);
      return true;
    }
    var note = n.rawNote;
    try {
      final audio = n.audioPath;
      if (audio != null) {
        final file = File(audio);
        if (await file.exists()) {
          final text = await api.transcribe(
              audio: await file.readAsBytes(), filename: 'note.m4a', hint: person.name);
          note = note.trim().isEmpty ? text.trim() : '${note.trimRight()} ${text.trim()}';
          await repo.update(n.id!, {'raw_note': note, 'audio_path': null});
          try {
            await file.delete();
          } on FileSystemException {
            // Already gone.
          }
        } else {
          await repo.update(n.id!, {'audio_path': null});
        }
      }
      if (note.trim().isEmpty) {
        await repo.update(n.id!, {'status': PendingNote.failed, 'error': 'No speech was detected.'});
        return true;
      }
      final body = await api.extractRaw(
        note: note,
        referenceDate: n.conversationDate,
        personName: person.name,
        knownPeople: await const PeopleRepository().list(),
      );
      await repo.update(n.id!, {'status': PendingNote.ready, 'result_json': jsonEncode(body)});
      await NotificationService.instance.showNow(
        notificationIdBase + n.id!,
        'Your note about ${person.name.split(' ').first} is ready',
        'The AI has gone through it. Tap to review what to save.',
        'pending:${n.id}',
      );
      return true;
    } on ApiException catch (e) {
      if (e.offline) return false;
      await repo.update(n.id!, {'status': PendingNote.failed, 'error': e.message});
      return true;
    }
  }

  /// The AI's suggestions for a processed note.
  static ExtractionResult? resultOf(PendingNote n) {
    final raw = n.resultJson;
    if (raw == null) return null;
    try {
      return ExtractionResult.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  /// Discards a pending note and its recording.
  static Future<void> discard(PendingNote n) async {
    final audio = n.audioPath;
    if (audio != null) {
      try {
        await File(audio).delete();
      } on FileSystemException {
        // Already gone.
      }
    }
    await const PendingNoteRepository().delete(n.id!);
  }
}

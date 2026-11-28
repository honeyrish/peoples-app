import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';

import '../data/repositories.dart';
import '../models/person.dart';
import 'assistant_context.dart';

/// Why [url] can't be used as the AI backend, or null if it is fine.
/// Release builds may only use https (Android blocks plain HTTP there, and
/// notes are personal data); debug builds may also use http for local dev.
String? backendUrlProblem(String url, {required bool release}) {
  final uri = Uri.tryParse(url.trim());
  if (uri == null || uri.host.isEmpty || !(uri.scheme == 'http' || uri.scheme == 'https')) {
    return 'Enter a valid http(s) URL.';
  }
  if (release && uri.scheme != 'https') {
    return 'The app needs an https:// backend URL (notes are sent there). '
        'See docs/DEPLOYMENT.md.';
  }
  return null;
}

class ApiException implements Exception {
  final String message;

  /// The backend couldn't be reached (no internet, or it timed out): worth
  /// retrying later.
  final bool offline;
  ApiException(this.message, {this.offline = false});
  @override
  String toString() => message;
}

class ExtractedMemory {
  String content;
  final String category;
  bool selected = true;
  ExtractedMemory(this.content, this.category);
}

class ExtractedCommitment {
  String description;
  DateTime? dueDate;
  final String? dueDateText;
  bool selected = true;
  ExtractedCommitment(this.description, this.dueDate, this.dueDateText);
}

class ExtractedDate {
  String title;
  DateTime? date;
  final String? dateText;
  final String eventType;
  bool selected;
  ExtractedDate(this.title, this.date, this.dateText, this.eventType)
      : selected = date != null; // can only be saved once it has a date
}

/// Backend suggestions. Mutable so the review screen can edit them in place.
class ExtractionResult {
  final String? personName;
  final int? matchedPersonId;
  final String summary;
  final List<ExtractedMemory> memories;
  final List<ExtractedCommitment> commitments;
  final List<ExtractedDate> importantDates;
  final String? followUpSuggestion;
  final List<String> warnings;

  ExtractionResult({
    required this.personName,
    required this.matchedPersonId,
    required this.summary,
    required this.memories,
    required this.commitments,
    required this.importantDates,
    required this.followUpSuggestion,
    required this.warnings,
  });

  factory ExtractionResult.fromJson(Map<String, dynamic> j) => ExtractionResult(
        personName: j['person_name'] as String?,
        matchedPersonId: j['matched_person_id'] as int?,
        summary: (j['summary'] as String?) ?? '',
        memories: [
          for (final m in (j['memories'] as List? ?? const []))
            ExtractedMemory(m['content'] as String, m['category'] as String),
        ],
        commitments: [
          for (final c in (j['commitments'] as List? ?? const []))
            ExtractedCommitment(c['description'] as String,
                parseDate(c['due_date']), c['due_date_text'] as String?),
        ],
        importantDates: [
          for (final d in (j['important_dates'] as List? ?? const []))
            ExtractedDate(d['title'] as String, parseDate(d['date']),
                d['date_text'] as String?, d['event_type'] as String),
        ],
        followUpSuggestion: j['follow_up_suggestion'] as String?,
        warnings: [for (final w in (j['warnings'] as List? ?? const [])) w as String],
      );
}

class AiApi {
  final SettingsRepository settings;
  final http.Client _client;

  AiApi({this.settings = const SettingsRepository(), http.Client? client})
      : _client = client ?? http.Client();

  Future<ExtractionResult> extract({
    required String note,
    required DateTime referenceDate,
    String? personName,
    List<Person> knownPeople = const [],
  }) async =>
      ExtractionResult.fromJson(await extractRaw(
          note: note, referenceDate: referenceDate, personName: personName, knownPeople: knownPeople));

  /// [extract]'s response as JSON (kept for notes reviewed later).
  Future<Map<String, dynamic>> extractRaw({
    required String note,
    required DateTime referenceDate,
    String? personName,
    List<Person> knownPeople = const [],
  }) async {
    return _post('/api/extract', {
      'note': note,
      'reference_date': DateFormat('yyyy-MM-dd').format(referenceDate),
      'person_name': personName,
      'known_people': [
        for (final p in knownPeople.take(500)) {'id': p.id, 'name': p.name},
      ],
    });
  }

  /// Asks a natural-language question about [records] (already retrieved on
  /// the device). The backend only answers from these records.
  Future<AskAnswer> ask({
    required String question,
    required DateTime today,
    required List<AssistantRecord> records,
  }) async {
    final body = await _post('/api/ask', {
      'question': question,
      'today': DateFormat('yyyy-MM-dd').format(today),
      'records': [for (final r in records) r.toJson()],
    });
    return AskAnswer.fromJson(body);
  }

  /// Suggests when to contact one person next and what to bring up. Build
  /// [payload] with `buildFollowUpRequest`.
  Future<FollowUpAdvice> suggestFollowUp(Map<String, Object?> payload) async =>
      FollowUpAdvice.fromJson(await _post('/api/suggest-follow-up', payload));

  /// "Before you meet" refresher. [payload] from `buildFollowUpRequest`.
  Future<MeetBrief> brief(Map<String, Object?> payload) async =>
      MeetBrief.fromJson(await _post('/api/brief', payload));

  /// Gift or plan ideas. [payload] from `buildFollowUpRequest`.
  Future<List<GiftIdea>> ideas(Map<String, Object?> payload, {String? occasion}) async {
    final body = await _post('/api/ideas', {...payload, if (occasion != null) 'occasion': occasion});
    return [
      for (final i in (body['ideas'] as List? ?? const []))
        GiftIdea(i['title'] as String, (i['why'] as String?) ?? ''),
    ];
  }

  /// AI wording of the morning briefing.
  Future<(String, List<String>)> briefing(DateTime today, List<AssistantRecord> records) async {
    final body = await _post('/api/briefing', {
      'today': DateFormat('yyyy-MM-dd').format(today),
      'records': [for (final r in records) r.toJson()],
    });
    return (
      (body['headline'] as String?) ?? '',
      [for (final l in (body['lines'] as List? ?? const [])) l['text'] as String],
    );
  }

  /// Best-guess speaker turns for a call transcript, or null if the AI's
  /// version wasn't faithful enough to use.
  Future<List<(bool, String)>?> labelSpeakers(String transcript, String personName) async {
    final body = await _post('/api/label-speakers', {
      'transcript': transcript.length > 20000 ? transcript.substring(0, 20000) : transcript,
      'person_name': personName,
    });
    if (body['reliable'] != true) return null;
    return [
      for (final t in (body['turns'] as List? ?? const []))
        (t['speaker'] == 'user', t['text'] as String),
    ];
  }

  /// Wakes a sleeping backend (free hosting plans spin down when idle) so the
  /// first AI request doesn't have to wait. Never throws.
  Future<void> warmUp() async {
    try {
      final base = (await settings.get(SettingsRepository.backendUrl)) ??
          SettingsRepository.defaultBackendUrl;
      if (backendUrlProblem(base, release: kReleaseMode) != null) return;
      await _client
          .get(Uri.parse('${base.replaceAll(RegExp(r'/+$'), '')}/api/health'))
          .timeout(const Duration(seconds: 90));
    } catch (_) {
      // Offline or asleep: the real request will report it.
    }
  }

  /// Transcribes a voice-note recording. [hint] (e.g. contact names) helps
  /// the speech model spell names the way the user does.
  Future<String> transcribe({
    required List<int> audio,
    required String filename,
    String? language,
    String? hint,
    Duration timeout = const Duration(seconds: 120),
  }) async {
    final body = await _send('/api/transcribe', timeout, (uri, headers) {
      final req = http.MultipartRequest('POST', uri)
        ..headers.addAll(headers)
        ..files.add(http.MultipartFile.fromBytes('audio', audio, filename: filename));
      if (language != null) req.fields['language'] = language;
      if (hint != null && hint.isNotEmpty) req.fields['hint'] = hint;
      return _client.send(req).then(http.Response.fromStream);
    });
    return (body['text'] as String?) ?? '';
  }

  Future<Map<String, dynamic>> _post(String path, Map<String, Object?> payload) =>
      _send(path, const Duration(seconds: 90), (uri, headers) {
        return _client.post(uri,
            headers: {...headers, 'Content-Type': 'application/json'},
            body: jsonEncode(payload));
      });

  /// Resolves the backend URL and token, sends the request and maps errors to
  /// user-facing [ApiException]s.
  Future<Map<String, dynamic>> _send(
    String path,
    Duration timeout,
    Future<http.Response> Function(Uri uri, Map<String, String> headers) send,
  ) async {
    final base = (await settings.get(SettingsRepository.backendUrl)) ??
        SettingsRepository.defaultBackendUrl;
    final token = await settings.effectiveAppToken();
    final problem = backendUrlProblem(base, release: kReleaseMode);
    if (problem != null) throw ApiException('$problem Update it in Settings.');
    final uri = Uri.parse('${base.replaceAll(RegExp(r'/+$'), '')}$path');

    final http.Response res;
    try {
      res = await send(uri, {if (token.isNotEmpty) 'X-App-Token': token})
          .timeout(timeout);
    } on TimeoutException {
      throw ApiException('The AI service took too long to respond.', offline: true);
    } catch (_) {
      throw ApiException('Could not reach the AI service. Check your internet connection.',
          offline: true);
    }

    Map<String, dynamic>? body;
    try {
      body = jsonDecode(res.body) as Map<String, dynamic>;
    } catch (_) {
      body = null;
    }
    if (res.statusCode != 200 || body == null) {
      throw ApiException((body?['error'] as String?) ?? 'Backend error (${res.statusCode}).');
    }
    return body;
  }
}

class AskFact {
  final String text;
  final List<String> refs;
  const AskFact(this.text, this.refs);
}

class AskAnswer {
  final String answer;
  final List<AskFact> facts;
  final List<String> suggestions;
  final bool grounded;
  final List<String> warnings;

  const AskAnswer({
    required this.answer,
    required this.facts,
    required this.suggestions,
    required this.grounded,
    required this.warnings,
  });

  factory AskAnswer.fromJson(Map<String, dynamic> j) => AskAnswer(
        answer: (j['answer'] as String?) ?? '',
        facts: [
          for (final f in (j['facts'] as List? ?? const []))
            AskFact(f['text'] as String, [for (final r in (f['refs'] as List)) r as String]),
        ],
        suggestions: [for (final s in (j['suggestions'] as List? ?? const [])) s as String],
        grounded: j['grounded'] == true,
        warnings: [for (final w in (j['warnings'] as List? ?? const [])) w as String],
      );
}

/// AI follow-up suggestion. [talkingPoints] cite the records they came from;
/// [message] is an AI-written draft, not a fact.
class FollowUpAdvice {
  final DateTime? suggestedDate;
  final String reason;
  final List<AskFact> talkingPoints;
  final String? message;
  final List<String> warnings;

  const FollowUpAdvice({
    required this.suggestedDate,
    required this.reason,
    required this.talkingPoints,
    required this.message,
    required this.warnings,
  });

  factory FollowUpAdvice.fromJson(Map<String, dynamic> j) => FollowUpAdvice(
        suggestedDate: parseDate(j['suggested_date']),
        reason: (j['reason'] as String?) ?? '',
        talkingPoints: [
          for (final f in (j['talking_points'] as List? ?? const []))
            AskFact(f['text'] as String, [for (final r in (f['refs'] as List)) r as String]),
        ],
        message: j['message'] as String?,
        warnings: [for (final w in (j['warnings'] as List? ?? const [])) w as String],
      );
}

class GiftIdea {
  final String title;
  final String why;
  const GiftIdea(this.title, this.why);
}

class MeetBrief {
  final String summary;
  final List<AskFact> facts;
  final List<String> questions;
  const MeetBrief(this.summary, this.facts, this.questions);

  factory MeetBrief.fromJson(Map<String, dynamic> j) => MeetBrief(
        (j['summary'] as String?) ?? '',
        [
          for (final f in (j['facts'] as List? ?? const []))
            AskFact(f['text'] as String, [for (final r in (f['refs'] as List)) r as String]),
        ],
        [for (final q in (j['questions'] as List? ?? const [])) q as String],
      );
}

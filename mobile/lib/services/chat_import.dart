// Reads exported WhatsApp chats ("Export chat" > "Without media"), so a
// shared chat can become a note about that person. Pure Dart, unit-tested.

class ChatMessage {
  final DateTime when;
  final String sender;
  final String text;
  const ChatMessage(this.when, this.sender, this.text);
}

class ParsedChat {
  final List<ChatMessage> messages;
  const ParsedChat(this.messages);

  /// Senders, most active first.
  List<String> get participants {
    final counts = <String, int>{};
    for (final m in messages) {
      counts[m.sender] = (counts[m.sender] ?? 0) + 1;
    }
    return counts.keys.toList()..sort((a, b) => counts[b]!.compareTo(counts[a]!));
  }

  DateTime? get lastDate => messages.isEmpty ? null : messages.last.when;
  DateTime? get firstDate => messages.isEmpty ? null : messages.first.when;

  /// The most recent messages as a note (newest kept when it must be cut),
  /// e.g. "12 Nov, Rahul: see you at 6".
  String toNote({int maxChars = 7000}) {
    final lines = <String>[];
    var size = 0;
    for (final m in messages.reversed) {
      final line = '${m.when.day} ${_months[m.when.month - 1]}, ${m.sender}: ${m.text}';
      if (size + line.length + 1 > maxChars) break;
      lines.add(line);
      size += line.length + 1;
    }
    return lines.reversed.join('\n');
  }
}

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

// Android: "12/11/2026, 9:41 pm - Rahul: hi"
// iPhone:  "[12/11/26, 9:41:05 PM] Rahul: hi"
final _line = RegExp(
  r'^\[?(\d{1,2})[/.\-](\d{1,2})[/.\-](\d{2,4}),?\s+(\d{1,2})[:.](\d{2})(?:[:.](\d{2}))?\s*([aApP]\.?\s?[mM]\.?)?\]?\s*(?:[-–]\s*)?([^:]{1,60}?):\s?(.*)$',
);

/// Lines WhatsApp writes for attachments and removed messages.
bool _isNoise(String text) {
  final t = text.trim().toLowerCase();
  return t.isEmpty ||
      t == '<media omitted>' ||
      t == 'null' ||
      t.contains('omitted>') ||
      t.endsWith('(file attached)') ||
      t == 'this message was deleted' ||
      t == 'you deleted this message' ||
      t == '<this message was edited>';
}

/// Parses an exported chat, or returns null when [text] doesn't look like one
/// (fewer than two messages).
ParsedChat? parseWhatsAppChat(String text) {
  final clean = text.replaceAll(' ', ' ').replaceAll('‎', '').replaceAll('\r', '');
  final raw = <(List<String>, String, String)>[]; // (date parts, sender, text)
  for (final line in clean.split('\n')) {
    final m = _line.firstMatch(line);
    if (m != null) {
      raw.add(([for (var g = 1; g <= 7; g++) m.group(g) ?? ''], m.group(8)!.trim(), m.group(9)!));
    } else if (raw.isNotEmpty && line.trim().isNotEmpty) {
      final last = raw.removeLast();
      raw.add((last.$1, last.$2, '${last.$3}\n$line'));
    }
  }
  if (raw.length < 2) return null;

  // Day/month order: India and most of the world write day first; US phones
  // write month first. Decide from values that can only be one or the other.
  var monthFirst = false;
  for (final r in raw) {
    if (int.parse(r.$1[0]) > 12) {
      monthFirst = false;
      break;
    }
    if (int.parse(r.$1[1]) > 12) monthFirst = true;
  }

  final messages = <ChatMessage>[];
  for (final (d, sender, body) in raw) {
    if (_isNoise(body)) continue;
    var day = int.parse(d[0]), month = int.parse(d[1]), year = int.parse(d[2]);
    if (monthFirst) (day, month) = (month, day);
    if (year < 100) year += 2000;
    var hour = int.parse(d[3]);
    final minute = int.parse(d[4]);
    final ampm = d[6].toLowerCase().replaceAll(RegExp(r'[^ap]'), '');
    if (ampm == 'p' && hour < 12) hour += 12;
    if (ampm == 'a' && hour == 12) hour = 0;
    if (month < 1 || month > 12 || day < 1 || day > 31 || hour > 23) continue;
    messages.add(ChatMessage(DateTime(year, month, day, hour, minute), sender, body.trim()));
  }
  return messages.length < 2 ? null : ParsedChat(messages);
}

/// "WhatsApp Chat with Rahul Sharma.txt" -> "Rahul Sharma".
String? chatNameFromFile(String? fileName) {
  if (fileName == null) return null;
  final m = RegExp(r'WhatsApp Chat (?:with|-)\s*(.+?)(?:\.txt|\.zip)?$', caseSensitive: false)
      .firstMatch(fileName.trim());
  final name = m?.group(1)?.trim();
  return (name == null || name.isEmpty) ? null : name;
}

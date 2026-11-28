import '../models/person.dart';
import 'call_history.dart' show phoneKey;

/// Forgiving name matching: "rahool", "Rahul bhai" and "rahul" all find
/// "Rahul Sharma". Pure Dart, unit-tested.

/// Respectful or familiar words people add to names; ignored when matching.
const _honorifics = {
  'bhai', 'bhaiya', 'bhaia', 'bhaiyya', 'bhaya', 'didi', 'di', 'ji', 'jee', 'sir', 'madam',
  'maam', 'mam', 'uncle', 'aunty', 'auntie', 'anna', 'akka', 'bro', 'sis', 'mr', 'mrs', 'ms',
  'dr', 'prof', 'sahab', 'saab', 'bhabhi', 'chacha', 'mama', 'mami', 'dada', 'dadi', 'nana',
  'nani', 'beta',
};

/// Lower-case words with honorifics removed.
List<String> nameTokens(String s) {
  final words = s
      .toLowerCase()
      .replaceAll(RegExp(r"[^a-z0-9ऀ-ॿ]+"), ' ')
      .split(' ')
      .where((w) => w.isNotEmpty)
      .toList();
  final kept = words.where((w) => !_honorifics.contains(w)).toList();
  return kept.isEmpty ? words : kept;
}

/// Folds common spelling variants of Indian and English names together
/// ("oo"/"u", "ee"/"i", "ph"/"f", doubled letters, a trailing "h").
String foldSpelling(String w) {
  var s = w
      .replaceAll('oo', 'u')
      .replaceAll('ou', 'u')
      .replaceAll('ee', 'i')
      .replaceAll('aa', 'a')
      .replaceAll('ph', 'f')
      .replaceAll('w', 'v')
      .replaceAll('z', 'j')
      .replaceAll('y', 'i')
      .replaceAll('ck', 'k')
      .replaceAll('q', 'k');
  s = s.replaceAllMapped(RegExp(r'(.)\1+'), (m) => m.group(1)!);
  if (s.length > 3 && s.endsWith('h')) s = s.substring(0, s.length - 1);
  return s;
}

/// Levenshtein distance, stopping early once it exceeds [max].
int editDistance(String a, String b, {int max = 3}) {
  if ((a.length - b.length).abs() > max) return max + 1;
  var prev = List<int>.generate(b.length + 1, (i) => i);
  for (var i = 1; i <= a.length; i++) {
    final cur = List<int>.filled(b.length + 1, 0);
    cur[0] = i;
    var rowMin = cur[0];
    for (var j = 1; j <= b.length; j++) {
      final cost = a[i - 1] == b[j - 1] ? 0 : 1;
      cur[j] = [prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + cost].reduce((x, y) => x < y ? x : y);
      if (cur[j] < rowMin) rowMin = cur[j];
    }
    if (rowMin > max) return max + 1;
    prev = cur;
  }
  return prev[b.length];
}

int _allowedTypos(int length) => length <= 3 ? 0 : (length <= 6 ? 1 : 2);

/// How well one typed word matches one name word: 3 exact, 2 prefix,
/// 1 close spelling, 0 no match.
int _tokenScore(String q, String n) {
  if (q == n) return 3;
  if (n.startsWith(q)) return 2;
  final fq = foldSpelling(q), fn = foldSpelling(n);
  if (fq == fn || (fq.length >= 2 && fn.startsWith(fq))) return 1;
  final cut = fn.length > fq.length + 1 ? fn.substring(0, fq.length) : fn;
  return editDistance(fq, cut, max: 2) <= _allowedTypos(fq.length) ? 1 : 0;
}

/// Match score of [query] against [name] (0 = no match). Every typed word
/// must match some word of the name.
int nameMatchScore(String query, String name) {
  final q = nameTokens(query);
  if (q.isEmpty) return 1;
  final n = nameTokens(name);
  if (n.isEmpty) return 0;
  if (name.toLowerCase().contains(query.trim().toLowerCase())) return 100;
  var total = 0;
  for (final t in q) {
    var best = 0;
    for (final w in n) {
      final s = _tokenScore(t, w);
      if (s > best) best = s;
    }
    if (best == 0) return 0;
    total += best;
  }
  return total;
}

/// [people] matching [query], best first (ties keep their order).
List<Person> fuzzyFilterPeople(String query, List<Person> people) {
  if (query.trim().isEmpty) return people;
  final scored = <(Person, int, int)>[];
  for (var i = 0; i < people.length; i++) {
    final s = nameMatchScore(query, people[i].name);
    if (s > 0) scored.add((people[i], s, i));
  }
  scored.sort((a, b) => a.$2 != b.$2 ? b.$2.compareTo(a.$2) : a.$3.compareTo(b.$3));
  return [for (final e in scored) e.$1];
}

/// People who are probably the same as a new person named [name] with
/// [phone]: same phone number, or a name that is the same apart from
/// spelling, honorifics or a missing surname.
///
/// [strict] skips the missing-surname rule (used for contact import, where
/// blocking a different "Rahul" would be worse than a duplicate).
List<Person> findDuplicates(String name, String? phone, List<Person> people,
    {int? excludeId, bool strict = false}) {
  final key = phoneKey(phone);
  final mine = nameTokens(name).map(foldSpelling).toList();
  final out = <Person>[];
  for (final p in people) {
    if (p.id != null && p.id == excludeId) continue;
    if (key != null && phoneKey(p.phone) == key) {
      out.add(p);
      continue;
    }
    final theirs = nameTokens(p.name).map(foldSpelling).toList();
    if (mine.isEmpty || theirs.isEmpty) continue;
    final a = mine.join(' '), b = theirs.join(' ');
    if (a == b || editDistance(a, b, max: 1) <= (a.length >= 6 ? 1 : 0)) {
      out.add(p);
      continue;
    }
    // "Rahul" vs "Rahul Sharma": same first name and one of them has no surname.
    if (!strict &&
        (mine.length == 1 || theirs.length == 1) &&
        mine.first == theirs.first &&
        mine.first.length >= 3) {
      out.add(p);
    }
  }
  return out;
}

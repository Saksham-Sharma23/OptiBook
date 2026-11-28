// Search keywords stored on every customer, bill and prescription (`keywords`).
//
// Firestore can't search inside text, so each record carries the words it can be
// found by: every prefix of each name word, the first digits and last four digits
// of the mobile number, and its bill/Rx number. One `array-contains` query on the
// longest typed word then finds the record; the other typed words are checked on
// the phone with [keywordsMatch].

/// Longest stored prefix. A longer typed word is looked up by its first 15 letters.
const kMaxPrefix = 15;

/// Keywords kept per record (the security rules allow up to 100).
const kMaxKeywords = 100;

final _separators = RegExp(r'[^\p{L}\p{M}\p{N}]+', unicode: true);
final _nonDigits = RegExp(r'\D');
final _trailingDigits = RegExp(r'(\d+)$');

/// A bill or Rx number as typed: INV-0042, RX-T-7F3K.
final _numberShape = RegExp(r'^[a-z0-9]{1,8}-(t-)?[a-z0-9]{1,10}$');

Iterable<String> _words(String s) => s.toLowerCase().split(_separators).where((w) => w.isNotEmpty);

String _cap(String w) => w.length > kMaxPrefix ? w.substring(0, kMaxPrefix) : w;

Iterable<String> _prefixes(String w, {int min = 1}) sync* {
  final end = w.length < kMaxPrefix ? w.length : kMaxPrefix;
  for (var i = min; i <= end; i++) {
    yield w.substring(0, i);
  }
}

/// The keywords for a record with these [names] (customer name, city…),
/// [mobiles] and bill/Rx [numbers].
List<String> searchKeywords({
  List<String> names = const [],
  List<String> mobiles = const [],
  List<String> numbers = const [],
}) {
  final out = <String>{};
  for (final no in numbers) {
    final n = no.trim().toLowerCase();
    if (n.isEmpty) continue;
    out.add(n);
    final digits = _trailingDigits.firstMatch(n)?.group(1);
    if (digits != null) {
      out
        ..add(digits) // 0042
        ..add(int.parse(digits).toString()); // 42
    }
  }
  for (final m in mobiles) {
    final d = m.replaceAll(_nonDigits, '');
    if (d.length < 3) continue;
    out.addAll(_prefixes(d, min: 3));
    if (d.length > 4) out.add(d.substring(d.length - 4)); // "last four digits"
  }
  for (final name in names) {
    for (final w in _words(name)) {
      out.addAll(_prefixes(w));
    }
  }
  return out.take(kMaxKeywords).toList();
}

/// The words of a query as they appear in keywords. A full bill/Rx number stays whole.
List<String> queryTerms(String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return const [];
  if (_numberShape.hasMatch(q) && q.contains(RegExp(r'\d'))) return [q];
  return _words(q).map(_cap).toSet().toList();
}

/// The single keyword the server is asked for: the longest typed word (fewest matches).
/// Null for an empty query.
String? searchToken(String query) {
  final terms = queryTerms(query);
  if (terms.isEmpty) return null;
  return terms.reduce((a, b) => b.length > a.length ? b : a);
}

/// True if every typed word is one of the record's keywords.
bool keywordsMatch(List<String> keywords, String query) {
  final terms = queryTerms(query);
  if (terms.isEmpty) return true;
  final set = keywords.toSet();
  return terms.every(set.contains);
}

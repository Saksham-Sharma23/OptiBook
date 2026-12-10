// Search keywords stored on every customer, bill and prescription (`keywords`).
//
// Firestore can't search inside text, so each record carries the words it can be
// found by: every prefix of each name word, the first digits and last four digits
// of the mobile number, and its bill/Rx number. One `array-contains` query on the
// longest typed word then finds the record; the other typed words are checked on
// the phone with [keywordsMatch].
//
// Two typed words ("ram kumar", "ram k") are looked up together: the person's first
// name word is also stored paired with the start of each other name word, both ways
// round ("ram k" … "ram kumar", "kumar r" … "kumar ram"). So a common surname doesn't
// push the right person past the first page of results. See [searchTokens].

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
  // Pairs last: if a very long name runs past the limit, these are what's left out.
  if (names.isNotEmpty) out.addAll(namePairs(names.first));
  return out.take(kMaxKeywords).toList();
}

/// "first other…" and "other first…" for the first word of [name] with each other word:
/// "Ram Kumar" gives "ram k" … "ram kumar" and "kumar r" … "kumar ram".
List<String> namePairs(String name) {
  final words = _words(name).map(_cap).toList();
  if (words.length < 2) return const [];
  final first = words.first;
  return [
    for (final other in words.skip(1).toSet())
      if (other != first) ...[
        for (final p in _prefixes(other)) '$first $p',
        for (final p in _prefixes(first)) '$other $p',
      ],
  ];
}

/// A phone number as people type it: "+91 98765 43210", "098765-43210", "(98765) 43210".
final _phoneShape = RegExp(r'^[\d\s+()-]+$');

/// The words of a query as they appear in keywords. A full bill/Rx number stays whole,
/// and a typed phone number becomes its digits, without +91 or a leading 0.
List<String> queryTerms(String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return const [];
  if (_phoneShape.hasMatch(q)) {
    var d = q.replaceAll(_nonDigits, '');
    // "2024-0042" is a bill number (a shop's prefix may be digits); a dash with 10 or
    // more digits, or spaces, + or brackets, make it a phone number.
    final phone = q.contains(RegExp(r'[\s+()]')) || (q.contains('-') && d.length >= 10);
    if (phone && d.isNotEmpty) {
      if (d.length == 12 && d.startsWith('91')) d = d.substring(2);
      if (d.length == 11 && d.startsWith('0')) d = d.substring(1);
      return [_cap(d)];
    }
  }
  if (_numberShape.hasMatch(q) && q.contains(RegExp(r'\d'))) return [q];
  return _words(q).map(_cap).toSet().toList();
}

/// The keywords the server is asked for, best first. Two typed name words become one
/// pair ("ram kumar"), which only the right people hold, followed by the longest single
/// word: records saved before pairs existed, or a first word typed only in part, are
/// found by that instead. Empty for an empty query.
List<String> searchTokens(String query) {
  final terms = queryTerms(query);
  if (terms.isEmpty) return const [];
  final longest = terms.reduce((a, b) => b.length > a.length ? b : a);
  final named = terms.where((t) => !t.contains(RegExp(r'\d'))).toList();
  return [if (named.length >= 2) '${named[0]} ${named[1]}', longest];
}

/// The single keyword the server is asked for: the longest typed word (fewest matches).
/// Null for an empty query.
String? searchToken(String query) {
  final tokens = searchTokens(query);
  return tokens.isEmpty ? null : tokens.last;
}

/// True if every typed word is one of the record's keywords.
bool keywordsMatch(List<String> keywords, String query) {
  final terms = queryTerms(query);
  if (terms.isEmpty) return true;
  final set = keywords.toSet();
  return terms.every(set.contains);
}

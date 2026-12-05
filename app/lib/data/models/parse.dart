// Tolerant readers for stored documents.
//
// Records come from the cloud, from other phones and from older or newer versions
// of the app, so no field can be trusted to have the expected type. These helpers
// never throw: a wrong or missing value becomes a sensible default. Only a record
// missing what it can't do without (see [BadRecord]) is skipped.

/// A stored record that can't be shown at all (for example a bill with no date).
/// Lists skip it and report it; see `readAll` in firestore_repositories.dart.
class BadRecord implements Exception {
  const BadRecord(this.reason);
  final String reason;

  @override
  String toString() => 'BadRecord: $reason';
}

/// The enum value called [name], or [fallback] for a missing or unknown name.
/// Unknown names appear when a newer version of the app adds a value.
T enumOr<T extends Enum>(List<T> values, Object? name, T fallback) {
  if (name is String) {
    for (final v in values) {
      if (v.name == name) return v;
    }
  }
  return fallback;
}

String str(Object? v, [String fallback = '']) => v is String ? v : fallback;

String? strOrNull(Object? v) => v is String ? v : null;

/// Any number (web delivers whole numbers as doubles) or numeric string.
double? numOrNull(Object? v) => switch (v) {
  num n when n.isFinite => n.toDouble(),
  String s => double.tryParse(s.trim()),
  _ => null,
};

double numOr(Object? v, [double fallback = 0]) => numOrNull(v) ?? fallback;

int? intOrNull(Object? v) => numOrNull(v)?.round();

int intOr(Object? v, [int fallback = 0]) => intOrNull(v) ?? fallback;

bool boolOr(Object? v, [bool fallback = false]) => v is bool ? v : fallback;

/// An ISO date string, a DateTime, or milliseconds since 1970.
DateTime? dateOrNull(Object? v) => switch (v) {
  DateTime d => d,
  String s => DateTime.tryParse(s),
  int ms => DateTime.fromMillisecondsSinceEpoch(ms),
  _ => null,
};

/// A date the record can't do without.
DateTime requiredDate(Object? v, String what) => dateOrNull(v) ?? (throw BadRecord('$what has no valid date'));

/// The string items of a list; anything else is dropped.
List<String> strings(Object? v) => v is List
    ? [
        for (final e in v)
          if (e is String) e,
      ]
    : const [];

/// A map with string keys, or null.
Map<String, dynamic>? mapOrNull(Object? v) => v is Map ? v.map((k, e) => MapEntry('$k', e)) : null;

/// The map items of a list; anything else is dropped.
List<Map<String, dynamic>> maps(Object? v) => v is List ? [for (final e in v) ?mapOrNull(e)] : const [];

/// Reads each of [items] with [read], skipping (and passing to [onBad]) those that throw.
List<T> readEach<S, T>(Iterable<S> items, T Function(S) read, {void Function(S item, Object error)? onBad}) {
  final out = <T>[];
  for (final i in items) {
    try {
      out.add(read(i));
    } catch (e) {
      onBad?.call(i, e);
    }
  }
  return out;
}

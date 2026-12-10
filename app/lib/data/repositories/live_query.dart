import 'dart:async';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../search.dart';
import 'repositories.dart' show kPageSize;

// Firestore listeners that cost as few reads as possible. On the free plan every
// shop shares one daily read budget, and a listener is charged for every record it
// delivers when it starts: so the same query is never opened twice, "Show more"
// reads only the next page, and a longer search word reuses the shorter one's results.

typedef Doc = QueryDocumentSnapshot<Map<String, dynamic>>;

/// One listener shared by everyone watching the same thing. It starts with the first
/// watcher and stops with the last; a watcher arriving meanwhile gets the latest value
/// at once and costs no reads.
class SharedStream<T> {
  SharedStream(this._open, {this.onIdle});

  final Stream<T> Function() _open;

  /// Called when the last watcher leaves (the listener has stopped).
  final void Function()? onIdle;

  StreamSubscription<T>? _sub;
  final _watchers = <StreamController<T>>[];
  T? _last;
  bool _hasValue = false;

  bool get hasValue => _hasValue;
  T? get value => _last;

  Stream<T> stream() {
    late final StreamController<T> out;
    out = StreamController<T>(
      onListen: () {
        _watchers.add(out);
        if (_hasValue) out.add(_last as T);
        _sub ??= _open().listen(_emit, onError: _fail);
      },
      onCancel: () {
        _watchers.remove(out);
        if (_watchers.isNotEmpty) return null;
        final sub = _sub;
        _sub = null;
        _hasValue = false;
        _last = null;
        onIdle?.call();
        return sub?.cancel();
      },
    );
    return out.stream;
  }

  void _emit(T v) {
    _last = v;
    _hasValue = true;
    for (final w in [..._watchers]) {
      w.add(v);
    }
  }

  void _fail(Object e, StackTrace st) {
    for (final w in [..._watchers]) {
      w.addError(e, st);
    }
  }
}

/// The lists of [parts] one after another, each record once (where it first appears).
/// Emits once every part has, then after every change to any of them.
Stream<List<T>> concatLatest<T>(List<Stream<List<T>>> parts, String Function(T) idOf) {
  if (parts.length == 1) return parts.single;
  late final StreamController<List<T>> out;
  final subs = <StreamSubscription<List<T>>>[];
  final latest = List<List<T>?>.filled(parts.length, null);
  void emit() {
    if (latest.any((l) => l == null)) return;
    final seen = <String>{};
    out.add([
      for (final l in latest)
        for (final x in l!)
          if (seen.add(idOf(x))) x,
    ]);
  }

  out = StreamController<List<T>>(
    onListen: () {
      for (var i = 0; i < parts.length; i++) {
        subs.add(
          parts[i].listen((v) {
            latest[i] = v;
            emit();
          }, onError: out.addError),
        );
      }
    },
    onCancel: () => Future.wait([for (final s in subs) s.cancel()]),
  );
  return out.stream;
}

/// An ordered query shown a page at a time.
///
/// Asking for a longer list used to start a new, longer query, which reads every
/// record shown so far again. Here each page is its own listener, and pages already
/// open are reused, so "Show more" reads only the records it adds:
/// * One page: the first [size] records.
/// * More: page 1 becomes "everything up to the record that ended it" (so new
///   records arriving at the top never push any out of it), and page n is [size]
///   records starting at the record that ended page n-1 (one record of overlap, so
///   a record removed from the page above can't leave a gap).
class PagedQuery {
  PagedQuery(this.base, {this.size = kPageSize});

  /// The ordered query, without a limit.
  final Query<Map<String, dynamic>> base;
  final int size;

  /// The record that ended each page when the next page was first asked for.
  final _cursors = <Doc>[];

  /// The last record of each page that currently holds a full page.
  final _ends = <int, Doc>{};

  final _windows = <String, SharedStream<List<Doc>>>{};

  /// Watchers showing more than one page. When none are left the pages are
  /// forgotten, so the next "Show more" starts from what's at the top then.
  int _deep = 0;

  /// Open pages, for tests.
  int get openPages => _windows.length;

  SharedStream<List<Doc>> _short(int limit) => _windows['first-$limit'] ??= SharedStream(
    () => base.limit(limit).snapshots().map((s) => s.docs),
    onIdle: () => _windows.remove('first-$limit'),
  );

  SharedStream<List<Doc>> _window(int i, int pages) {
    final String key;
    final Query<Map<String, dynamic>> q;
    final int full; // records that make the page full; 0 when it has no limit
    if (i == 0 && pages == 1) {
      key = 'head';
      q = base.limit(size);
      full = size;
    } else if (i == 0) {
      key = 'head-to-${_cursors[0].id}';
      q = base.endAtDocument(_cursors[0]);
      full = 0;
    } else {
      key = 'page-from-${_cursors[i - 1].id}';
      q = base.startAtDocument(_cursors[i - 1]).limit(size + 1);
      full = size + 1;
    }
    return _windows[key] ??= SharedStream(
      () => q.snapshots().map((s) {
        if (full > 0) {
          if (s.docs.length >= full) {
            _ends[i] = s.docs.last;
          } else {
            _ends.remove(i);
          }
        }
        return s.docs;
      }),
      onIdle: () => _windows.remove(key),
    );
  }

  /// At least [limit] records when there are that many, live. A list shorter than a
  /// page (Home's latest few) reads only what it shows.
  Stream<List<Doc>> watch(int limit) {
    if (limit < size) return _short(limit).stream();
    final want = max(1, (limit + size - 1) ~/ size);
    // A page can be added only after the page before it has loaded full.
    while (_cursors.length < want - 1 && _ends[_cursors.length] != null) {
      _cursors.add(_ends[_cursors.length]!);
    }
    final pages = min(want, _cursors.length + 1);
    final merged = concatLatest([for (var i = 0; i < pages; i++) _window(i, pages).stream()], (d) => d.id);
    if (pages == 1) return merged;

    StreamSubscription<List<Doc>>? sub;
    late final StreamController<List<Doc>> out;
    out = StreamController<List<Doc>>(
      onListen: () {
        _deep++;
        sub = merged.listen(out.add, onError: out.addError);
      },
      onCancel: () async {
        await sub?.cancel();
        if (--_deep == 0) {
          _cursors.clear();
          _ends.removeWhere((page, _) => page > 0);
        }
      },
    );
    return out.stream;
  }
}

/// Live searches by keyword, shared and reused.
///
/// The server is asked for the records holding the longest typed word (see search.dart).
/// When a search for "ram" came back complete (fewer than its limit), every record
/// matching "rame" is among those results: they are filtered on the phone instead of
/// asking the server again. Typing a name letter by letter then costs one or two
/// queries instead of one per pause.
class KeywordSearches<T> {
  KeywordSearches(this._open, this._matches);

  /// Starts the server query for records holding [token], at most [limit].
  final Stream<List<T>> Function(String token, int limit) _open;

  /// Whether a record matches every word of the query.
  final bool Function(T record, String query) _matches;

  final _live = <String, ({String token, int limit, SharedStream<List<T>> results})>{};

  /// Searches open now, for tests.
  int get openSearches => _live.length;

  Stream<List<T>> search(String query, int limit) {
    final tokens = searchTokens(query);
    if (tokens.isEmpty) throw ArgumentError('An empty search has no keyword');
    List<T> only(List<T> l) => l.where((x) => _matches(x, query)).toList();
    // Two name words: the pair first, which only the right people hold. Nothing for
    // it (a record saved before pairs, or a first word typed in part): the longest
    // single word, as before.
    final raw = tokens.length == 1
        ? _results(tokens.single, limit)
        : _orElse(_results(tokens.first, limit), () => _results(tokens.last, limit));
    return raw.map(only);
  }

  Stream<List<T>> _results(String token, int limit) {
    final reuse = _reusable(token, limit);
    if (reuse != null) return reuse.stream();
    final key = '$token|$limit';
    return (_live[key] ??= (
      token: token,
      limit: limit,
      results: SharedStream(() => _open(token, limit), onIdle: () => _live.remove(key)),
    )).results.stream();
  }

  /// [first]'s results while it has any; [fallback]'s while it has none. The fallback
  /// query is opened only when needed and closed again when [first] finds something.
  static Stream<List<R>> _orElse<R>(Stream<List<R>> first, Stream<List<R>> Function() fallback) {
    StreamSubscription<List<R>>? a;
    StreamSubscription<List<R>>? b;
    late final StreamController<List<R>> out;
    out = StreamController<List<R>>(
      onListen: () {
        a = first.listen((l) {
          if (l.isNotEmpty) {
            b?.cancel();
            b = null;
            out.add(l);
          } else {
            b ??= fallback().listen(out.add, onError: out.addError);
          }
        }, onError: out.addError);
      },
      onCancel: () async {
        await b?.cancel();
        await a?.cancel();
      },
    );
    return out.stream;
  }

  /// An open search whose complete results hold every match for [token]: the same
  /// word, or a shorter start of it. Only for plain words and digits: a bill number
  /// ("inv-0042") is a keyword only whole, not by its first letters.
  SharedStream<List<T>>? _reusable(String token, int limit) {
    if (token.contains('-')) return null;
    ({String token, int limit, SharedStream<List<T>> results})? best;
    for (final e in _live.values) {
      final complete = e.results.hasValue && e.results.value!.length < e.limit;
      final covers = e.token == token || (complete && token.startsWith(e.token) && !e.token.contains('-'));
      if (e.limit == limit && covers && (best == null || e.token.length > best.token.length)) best = e;
    }
    return best?.results;
  }
}

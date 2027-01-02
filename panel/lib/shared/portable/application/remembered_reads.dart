import "package:typewriter_panel/typewriter_panel.dart";

/// What one reader took from a source [S], so that a change reaches only who
/// reads something else after it.
///
/// Whoever hands the source out notes each read with its answer. [follow] asks
/// the same of a newer source. When all answers are the same, [now] is that
/// newer one from then on, so what runs later never works with an old one.
/// Otherwise [now] stays as it is, and the reader has to read again with reads
/// of its own.
///
/// A source can itself be handed out by other reads, as a part inside another
/// part has it. A read is then noted by all of them, so the outer one never
/// stays as it was while the inner one has to change.
final class RememberedReads<S> {
  RememberedReads(this._now);

  static var _together = false;

  /// Works [read] out without anybody noting what it goes through.
  static T _asOne<T>(T Function() read) {
    final before = _together;
    _together = true;
    try {
      return read();
    } finally {
      _together = before;
    }
  }

  S _now;
  final _notes = <Object, _Note<Object?>>{};

  /// The source that what was read holds for.
  S get now => _now;

  /// Answers [read], known by [key], and remembers the answer. [read] takes it
  /// from [now] each time it is asked.
  T note<T>(Object key, T Function() read) {
    if (_together) return read();
    if (_notes[key] case final _Note<T> known) return known.answer;
    try {
      final answer = read();
      _notes[key] = _Note(read, answer);
      return answer;
    } on Object {
      _notes[key] = _Note.failed(read);
      rethrow;
    }
  }

  /// Whether [next] answers everything that was read the same.
  bool follow(S next) {
    final before = _now;
    if (identical(before, next)) return true;
    _now = next;
    final answers = <Object?>[];
    for (final MapEntry(:key, value: note) in _notes.entries) {
      // TEMPORARY
      if (note.holds == null) debugPrint("CHANGED ${"$key".replaceAll("\n", " ").substring(0, min(160, "$key".replaceAll("\n", " ").length))}");
      if (note.holds case (:final answer)) {
        answers.add(answer);
      } else {
        _now = before;
        return false;
      }
    }
    // The newer ones share more with the source after this one.
    for (final (index, note) in _notes.values.indexed) {
      note.renew(answers[index]);
    }
    return true;
  }
}

/// Works [read] out as one answer: what it goes through does not count, only
/// what comes of it.
T readAsOne<T>(T Function() read) => RememberedReads._asOne(read);

final class _Note<T> {
  _Note(this._read, T answer) : _answer = answer, _failed = false;
  _Note.failed(this._read) : _answer = null, _failed = true;

  final T Function() _read;
  T? _answer;
  final bool _failed;

  T get answer => _failed ? _read() : _answer as T;

  /// The answer now when it is the same as before, or null when it is not.
  /// What could not be answered has to be tried again by the reader.
  ({Object? answer})? get holds {
    if (_failed) return null;
    try {
      final now = _read();
      return _same(now, _answer) ? (answer: now) : null;
    } on Object {
      return null;
    }
  }

  // ignore: use_setters_to_change_properties, it is done to all notes at once.
  void renew(Object? answer) => _answer = answer as T;
}

bool _same(Object? left, Object? right) =>
    identical(left, right) ||
    const DeepCollectionEquality().equals(left, right);

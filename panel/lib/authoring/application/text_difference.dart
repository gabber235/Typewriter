import "package:typewriter_panel/typewriter_panel.dart";

/// Whether a piece of a text was there before, is there now, or both.
enum TextChange { kept, removed, added, skipped }

/// A piece of text that changed as a whole or not at all.
@immutable
final class TextPiece {
  const TextPiece(this.change, this.text);

  final TextChange change;
  final String text;

  @override
  bool operator ==(Object other) =>
      other is TextPiece && other.change == change && other.text == text;

  @override
  int get hashCode => Object.hash(change, text);

  @override
  String toString() => "${change.name}($text)";
}

/// The words that make [before] into [after]. A long stretch in which nothing
/// changed is cut to the words next to a change, with [TextChange.skipped]
/// where the rest was.
///
/// Only a text that is still mostly the same gets marks. Of one that was
/// largely written again the whole old text goes and the whole new one comes,
/// since two texts beside each other read better than marks on every other word.
List<TextPiece> textDifference(String before, String after) {
  if (before == after) return [TextPiece(TextChange.kept, before)];
  final old = _wordsOf(before);
  final now = _wordsOf(after);
  var start = 0;
  while (start < old.length && start < now.length && old[start] == now[start]) {
    start++;
  }
  var oldEnd = old.length;
  var nowEnd = now.length;
  while (oldEnd > start &&
      nowEnd > start &&
      old[oldEnd - 1] == now[nowEnd - 1]) {
    oldEnd--;
    nowEnd--;
  }
  final pieces = _withoutSpecks([
    for (final word in old.take(start)) TextPiece(TextChange.kept, word),
    ..._between(old.sublist(start, oldEnd), now.sublist(start, nowEnd)),
    for (final word in old.skip(oldEnd)) TextPiece(TextChange.kept, word),
  ]);
  final kept = pieces
      .where((it) => it.change == TextChange.kept)
      .map((it) => it.text.length)
      .sum;
  // Something put in or taken out leaves the rest as easy to read as it was.
  final oneWay = pieces.where((it) => it.change != TextChange.kept).length == 1;
  final longest = max(before.length, after.length);
  if (kept < longest * (oneWay ? _leastBeside : _leastShared)) {
    return [
      if (before.isNotEmpty) TextPiece(TextChange.removed, before),
      if (after.isNotEmpty) TextPiece(TextChange.added, after),
    ];
  }
  return _shortened(pieces);
}

/// How much of a text has to stay for it to still be the same text, in general
/// and when words only came or only went in one place.
const _leastShared = 0.6;
const _leastBeside = 0.25;

/// The most pairs of words worth comparing. Above it the middle of a text
/// counts as rewritten, so a whole book cannot stop the panel.
const _mostPairs = 160000;

/// How much of an unchanged stretch stays next to a change.
const _context = 40;

final _word = RegExp(r"\s+|[\p{L}\p{N}_']+|[^\s\p{L}\p{N}_']", unicode: true);

List<String> _wordsOf(String text) => [
  for (final match in _word.allMatches(text)) match[0]!,
];

/// The longest shared row of words, with everything else taken out or put in.
List<TextPiece> _between(List<String> old, List<String> now) {
  List<TextPiece> all(TextChange change, List<String> words) => [
    for (final word in words) TextPiece(change, word),
  ];
  if (old.isEmpty || now.isEmpty || old.length * now.length > _mostPairs) {
    return [...all(TextChange.removed, old), ...all(TextChange.added, now)];
  }
  final width = now.length + 1;
  final shared = Uint32List((old.length + 1) * width);
  for (var i = old.length - 1; i >= 0; i--) {
    for (var j = now.length - 1; j >= 0; j--) {
      shared[i * width + j] = old[i] == now[j]
          ? shared[(i + 1) * width + j + 1] + 1
          : max(shared[(i + 1) * width + j], shared[i * width + j + 1]);
    }
  }
  final pieces = <TextPiece>[];
  var i = 0;
  var j = 0;
  while (i < old.length || j < now.length) {
    if (i < old.length && j < now.length && old[i] == now[j]) {
      pieces.add(TextPiece(TextChange.kept, old[i]));
      i++;
      j++;
    } else if (j == now.length ||
        i < old.length &&
            shared[(i + 1) * width + j] >= shared[i * width + j + 1]) {
      pieces.add(TextPiece(TextChange.removed, old[i++]));
    } else {
      pieces.add(TextPiece(TextChange.added, now[j++]));
    }
  }
  return pieces;
}

/// The pieces with every stretch that stayed between two bigger changes made
/// part of them: a shared "the" in a sentence that was written again is chance.
List<TextPiece> _withoutSpecks(List<TextPiece> words) {
  var pieces = _joined(words);
  while (true) {
    int changed(Iterable<TextPiece> around) => max(
      _lengthOf(around, TextChange.removed),
      _lengthOf(around, TextChange.added),
    );
    final speck = pieces.indexed.firstWhereOrNull((it) {
      final (index, piece) = it;
      if (piece.change != TextChange.kept) return false;
      final before = pieces
          .take(index)
          .toList()
          .reversed
          .takeWhile((it) => it.change != TextChange.kept);
      final after = pieces
          .skip(index + 1)
          .takeWhile((it) => it.change != TextChange.kept);
      final length = piece.text.trim().length;
      return length < changed(before) && length < changed(after);
    });
    if (speck == null) return pieces;
    final (index, piece) = speck;
    pieces = _joined([
      ...pieces.take(index),
      TextPiece(TextChange.removed, piece.text),
      TextPiece(TextChange.added, piece.text),
      ...pieces.skip(index + 1),
    ]);
  }
}

int _lengthOf(Iterable<TextPiece> pieces, TextChange change) =>
    pieces.where((it) => it.change == change).map((it) => it.text.length).sum;

/// Neighbours of the same kind as one piece. A lone space between two changes
/// belongs to them, so a changed sentence reads as one mark.
List<TextPiece> _joined(List<TextPiece> pieces) {
  final joined = <TextPiece>[];
  final removed = StringBuffer();
  final added = StringBuffer();
  void flush() {
    if (removed.isNotEmpty) {
      joined.add(TextPiece(TextChange.removed, "$removed"));
    }
    if (added.isNotEmpty) joined.add(TextPiece(TextChange.added, "$added"));
    removed.clear();
    added.clear();
  }

  for (final (index, piece) in pieces.indexed) {
    switch (piece.change) {
      case TextChange.removed:
        removed.write(piece.text);
      case TextChange.added:
        added.write(piece.text);
      case TextChange.kept || TextChange.skipped:
        final next = pieces.elementAtOrNull(index + 1);
        if (piece.text.trim().isEmpty &&
            removed.isNotEmpty &&
            added.isNotEmpty &&
            next != null &&
            next.change != TextChange.kept) {
          removed.write(piece.text);
          added.write(piece.text);
          continue;
        }
        flush();
        final last = joined.lastOrNull;
        if (last?.change == TextChange.kept) {
          joined.last = TextPiece(TextChange.kept, last!.text + piece.text);
        } else {
          joined.add(piece);
        }
    }
  }
  flush();
  return joined;
}

List<TextPiece> _shortened(List<TextPiece> pieces) => [
  for (final (index, piece) in pieces.indexed)
    if (piece.change != TextChange.kept)
      piece
    else
      ..._ends(piece, first: index == 0, last: index == pieces.length - 1),
];

/// What of an unchanged [piece] stands next to a change.
List<TextPiece> _ends(
  TextPiece piece, {
  required bool first,
  required bool last,
}) {
  final text = piece.text;
  final room = first || last ? _context : 2 * _context;
  // Hiding a word or two saves nothing.
  if (text.length <= room + _context) return [piece];
  final head = first ? 0 : text.indexOf(_space, _context);
  final tail = last
      ? text.length
      : text.lastIndexOf(_space, text.length - _context);
  if (head < 0 || tail < 0 || head >= tail) return [piece];
  return [
    if (head > 0) TextPiece(TextChange.kept, text.substring(0, head)),
    TextPiece(TextChange.skipped, text.substring(head, tail)),
    if (tail < text.length) TextPiece(TextChange.kept, text.substring(tail)),
  ];
}

final _space = RegExp(r"\s");

import "package:typewriter_panel/typewriter_panel.dart";

part "tree_diff.freezed.dart";

/// Row changes required to transform one visible tree list into another.
///
/// Removals are ordered from the end toward the start because consumers apply
/// them directly to an indexed animated list. Insertions use their target
/// indices in the next list.
@freezed
abstract class SearchTreeDiff with _$SearchTreeDiff {
  const factory SearchTreeDiff({
    required List<SearchTreeRemoval> removals,
    required List<SearchTreeInsertion> insertions,
  }) = _SearchTreeDiff;
}

/// One row removed from the previous visible list.
@freezed
abstract class SearchTreeRemoval with _$SearchTreeRemoval {
  const factory SearchTreeRemoval({
    required int index,
    required SearchTreeRow row,
  }) = _SearchTreeRemoval;
}

/// One row inserted into the next visible list.
@freezed
abstract class SearchTreeInsertion with _$SearchTreeInsertion {
  const factory SearchTreeInsertion({
    required int index,
    required SearchTreeRow row,
  }) = _SearchTreeInsertion;
}

/// Computes keyed additions and removals while retaining the longest stable
/// subsequence in place.
SearchTreeDiff diffSearchTreeRows({
  required List<SearchTreeRow> previous,
  required List<SearchTreeRow> next,
}) {
  final previousKeys = previous.map((row) => row.key).toList();
  final nextKeys = next.map((row) => row.key).toList();
  final stableKeys = _longestCommonSubsequence(previousKeys, nextKeys).toSet();

  final removals = <SearchTreeRemoval>[];
  for (var i = previous.length - 1; i >= 0; i--) {
    final row = previous[i];
    if (!stableKeys.contains(row.key)) {
      removals.add(SearchTreeRemoval(index: i, row: row));
    }
  }

  final insertions = <SearchTreeInsertion>[];
  for (var i = 0; i < next.length; i++) {
    final row = next[i];
    if (!stableKeys.contains(row.key)) {
      insertions.add(SearchTreeInsertion(index: i, row: row));
    }
  }

  return SearchTreeDiff(removals: removals, insertions: insertions);
}

/// Puts rows of [next] in the place of gap rows of [previous], and gap rows in
/// the place of rows that were dropped.
///
/// A gap and the results it stands for take the same places in a list, so
/// neither arrives or leaves. The result still differs from [next] where rows
/// really came or went, which [diffSearchTreeRows] tells.
List<SearchTreeRow> fillSearchTreeGaps({
  required List<SearchTreeRow> previous,
  required List<SearchTreeRow> next,
}) {
  final previousKeys = previous.map((row) => row.key).toList();
  final known = previousKeys.toSet();
  final stable = _longestCommonSubsequence(
    previousKeys,
    next.map((row) => row.key).toList(),
  );

  final filled = [...previous];
  var from = 0;
  var to = 0;
  for (final key in [...stable, null]) {
    // Between two rows that stay, both lists show the same places.
    while (from < previous.length &&
        to < next.length &&
        previous[from].key != key &&
        next[to].key != key) {
      final replacement = next[to++];
      final place = from++;
      if (previous[place] is! SearchTreeGapRow &&
          replacement is! SearchTreeGapRow) {
        continue;
      }
      // A row that moved here is still elsewhere in the list.
      if (!known.contains(replacement.key)) filled[place] = replacement;
    }
    while (from < previous.length && previous[from].key != key) {
      from++;
    }
    while (to < next.length && next[to].key != key) {
      to++;
    }
    from++;
    to++;
  }
  return filled;
}

/// The longest keys both lists have in the same order.
///
/// Finds them by the places of equal keys instead of comparing every pair, so a
/// list of thousands of rows costs about its length.
List<String> _longestCommonSubsequence(
  List<String> previous,
  List<String> next,
) {
  final places = <String, List<int>>{};
  for (var i = 0; i < previous.length; i++) {
    places.putIfAbsent(previous[i], () => []).add(i);
  }

  // The best start of a common sequence of each length, built from the end:
  // the one furthest back in `previous` leaves the most room before it.
  final best = <_CommonKey>[];
  for (final key in next.reversed) {
    for (final place in places[key] ?? const <int>[]) {
      // The first one that starts no later than this place.
      var length = 0;
      for (var end = best.length; length < end;) {
        final middle = (length + end) ~/ 2;
        if (best[middle].place > place) {
          length = middle + 1;
        } else {
          end = middle;
        }
      }
      final common = _CommonKey(
        key,
        place,
        length == 0 ? null : best[length - 1],
      );
      if (length == best.length) {
        best.add(common);
      } else {
        best[length] = common;
      }
    }
  }

  final sequence = <String>[];
  for (var common = best.lastOrNull; common != null; common = common.rest) {
    sequence.add(common.key);
  }
  return sequence;
}

/// A key at [place] with the common keys after it.
class _CommonKey {
  const _CommonKey(this.key, this.place, this.rest);

  final String key;
  final int place;
  final _CommonKey? rest;
}

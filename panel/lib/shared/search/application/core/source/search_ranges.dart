import "package:typewriter_panel/typewriter_panel.dart";

/// The part of a long result a [RangedSearchSource] holds, cut into ranges of
/// [size] rows by position.
///
/// It answers what such a source has to decide: which ranges a list needs
/// ([wantedBy]), which of those to read next ([missing]) and which to drop
/// ([keeping]). The source reads, and starts over with an empty value when the
/// rows it read are no longer true.
///
/// The first range is always held, since the first result is what Enter and the
/// number shortcuts mean. Any other range is held while it is near what the
/// list shows or has a row the list keeps, so what is held never grows with how
/// far someone scrolled.
@immutable
final class SearchRanges<R> {
  const SearchRanges({
    required this.size,
    required this.gapId,
    required this.idOf,
  }) : assert(size > 0),
       total = null,
       _held = const {};

  const SearchRanges._(
    this.size,
    this.gapId,
    this.idOf,
    this.total,
    this._held,
  );

  /// How many rows before the end of a range the next one is wanted.
  static const margin = 25;

  /// How many rows one range has; only the last may have fewer.
  final int size;

  /// Starts the ID of every gap.
  final String gapId;

  /// The ID of the [SearchResult] that shows a row.
  final String Function(R row) idOf;

  /// How many rows the whole result has; null until a range was read.
  final int? total;

  /// The rows of each range by its index.
  final Map<int, List<R>> _held;

  /// The position of the first row of range [index].
  int startOf(int index) => index * size;

  /// Holds [rows] as range [index] of a result of [total] rows.
  SearchRanges<R> withRange(int index, List<R> rows, {required int total}) {
    // Nothing follows an empty range, whatever the total says. Without this a
    // wrong total would be asked for forever.
    final known = rows.isEmpty ? min(total, startOf(index)) : total;
    return SearchRanges._(size, gapId, idOf, known, {
      for (final MapEntry(:key, :value) in {..._held, index: rows}.entries)
        if (key == 0 || startOf(key) < known) key: value,
    });
  }

  /// The ranges a list with [demand] needs, or null when it shows none of these
  /// rows.
  ///
  /// The same demand on the same ranges gives an equal set, so a source that
  /// acts only on a changed set neither repeats a read nor retries a failed one
  /// on its own.
  Set<int>? wantedBy(SearchDemand demand) {
    final wanted = {0};
    var shown = false;
    for (final MapEntry(key: index, value: rows) in _held.entries) {
      for (final (offset, row) in rows.indexed) {
        final id = idOf(row);
        if (demand.kept.contains(id)) wanted.add(index);
        if (!demand.visible.contains(id)) continue;
        shown = true;
        final position = startOf(index) + offset;
        wanted
          ..add(index)
          ..add(max(0, position - margin) ~/ size)
          ..add((position + margin) ~/ size);
      }
    }
    for (final index in _gaps) {
      if (!demand.visible.contains(_gapIdOf(index))) continue;
      shown = true;
      wanted.add(index);
    }
    return shown ? wanted.where(_exists).toSet() : null;
  }

  /// The first of the [wanted] ranges that is not held.
  int? missing(Set<int> wanted) => wanted
      .where((index) => _exists(index) && !_held.containsKey(index))
      .minOrNull;

  /// Drops every range further than one range from all [wanted] ones. Keeping
  /// the neighbours lets someone scroll back and forth without reading again.
  SearchRanges<R> keeping(Set<int> wanted) {
    final near = {
      for (final index in wanted) ...[index - 1, index, index + 1],
    };
    if (_held.keys.every(near.contains)) return this;
    return SearchRanges._(size, gapId, idOf, total, {
      for (final MapEntry(:key, :value) in _held.entries)
        if (near.contains(key)) key: value,
    });
  }

  /// The held rows as [nodeOf] shows them, leaving out those it gives null for,
  /// with a [SearchGapNode] for each range missing between them and for the
  /// range after the last. That last gap also counts the rows beyond it.
  List<SearchNode> nodes(SearchNode? Function(R row) nodeOf) => [
    for (var index = 0; index <= _reached; index++)
      if (_held[index] case final rows?)
        ...rows.map(nodeOf).nonNulls
      else if (_exists(index))
        SearchNode.gap(
          id: _gapIdOf(index),
          count: min(size, total! - startOf(index)),
          beyond: index == _reached ? max(0, total! - startOf(index + 1)) : 0,
        ),
  ];

  /// The last range the list shows anything of.
  int get _reached => total == null ? -1 : (_held.keys.maxOrNull ?? -1) + 1;

  Iterable<int> get _gaps sync* {
    for (var index = 0; index <= _reached; index++) {
      if (!_held.containsKey(index) && _exists(index)) yield index;
    }
  }

  /// Whether range [index] can have rows; the first is worth asking for before
  /// any total is known.
  bool _exists(int index) => switch (total) {
    final total? => startOf(index) < total,
    null => true,
  };

  String _gapIdOf(int index) => "$gapId:$index";
}

/// A [SearchRanges] of a result that stays live, whose order waits while
/// someone looks at it.
///
/// When the result changed, its reader starts over with [restarted], asks for
/// each [nextRead] and passes the answers to [answered]. Once nothing is left to
/// read, [settled] decides what the list may show. Rows that left the result go
/// at once, and rows that arrive after all others appear at once. Anything that
/// would move a row the list shows waits, and [orderWaits] tells so until the
/// person asks for the new order and it is [accepted].
///
/// This holds positions and keys only. The reader shows each row with its
/// current values, also while the order waits.
@immutable
final class LiveSearchRanges<R> {
  /// Starts with nothing read. One read can ask about [namesAtOnce] rows by name.
  const LiveSearchRanges(this.current, {required this.namesAtOnce})
    : assert(namesAtOnce > 0),
      _earlier = null,
      _belonging = const {},
      _asking = null,
      _followed = null,
      _span = null;

  const LiveSearchRanges._(
    this.current, {
    required this.namesAtOnce,
    this._earlier,
    this._belonging = const {},
    this._asking,
    this._followed,
    this._span,
  });

  /// The result as it is now, as far as it was read.
  final SearchRanges<R> current;

  /// How many rows one [LiveSearchRead.among] may name.
  final int namesAtOnce;

  /// The rows in the order the list had them, while that differs from [current]
  /// or it is not known yet whether it does.
  final SearchRanges<R>? _earlier;

  /// Rows known to be in the result now although [current] may not hold them.
  final Set<R> _belonging;

  /// The question about rows by name whose answer has more to come.
  final LiveSearchRead<R>? _asking;

  /// The rows to find in the new order once it was [accepted]; null before.
  final Set<R>? _followed;

  /// The ranges the first row that is still to be found can be in.
  final ({R row, int low, int high})? _span;

  /// What the list shows. It changes only when [settled].
  SearchRanges<R> get shown => _earlier ?? current;

  /// Whether [shown] is in an earlier order than the result has now.
  bool get orderWaits => _earlier != null;

  /// Reads the result again after it changed. Nothing known of it still counts,
  /// except where the shown rows are when someone has [seen] them, and that the
  /// new order was [accepted].
  LiveSearchRanges<R> restarted({required bool seen}) => LiveSearchRanges._(
    SearchRanges(size: current.size, gapId: current.gapId, idOf: current.idOf),
    namesAtOnce: namesAtOnce,
    earlier: seen ? shown : null,
    followed: _followed,
  );

  /// Lets the next [settled] value show the new order.
  ///
  /// The rows with [kept] IDs, which the person has the focus on or selected, may
  /// have moved to where nothing was read. [nextRead] then looks for the range
  /// each is in, halving where it can be, so they are there when the order
  /// changes. That compares two rows by name, so a reader that can name only one
  /// at a time lets them go.
  LiveSearchRanges<R> accepted(Set<String> kept) => LiveSearchRanges._(
    current,
    namesAtOnce: namesAtOnce,
    earlier: _earlier,
    belonging: _belonging,
    asking: _asking,
    followed: {
      if (namesAtOnce > 1)
        for (final row in shown._rows)
          if (kept.contains(current.idOf(row))) row,
    },
  );

  /// What to read before this can be [settled] on the [wanted] ranges, or null.
  ///
  /// A shown row that is in none of the ranges read again either left the result
  /// or moved far away. The answer decides whether it goes or stays, so the
  /// reader is asked about it by name.
  LiveSearchRead<R>? nextRead(Set<int> wanted) {
    if (current.missing(wanted) case final index?) {
      return LiveSearchRead._(index: index, from: current.startOf(index));
    }
    if (_asking case final asking?) return asking;
    if (_followed != null) return _nextToFollow();
    final known = _known;
    final unknown = {
      for (final index in wanted)
        for (final row in _earlier?._held[index] ?? <R>[])
          if (!known.contains(row)) row,
    };
    if (unknown.isEmpty) return null;
    return LiveSearchRead._(among: unknown.take(namesAtOnce).toSet(), from: 0);
  }

  ({R row, int low, int high})? get _nextSpan {
    final held = current._rows.toSet();
    final row = _followed!.firstWhereOrNull((row) => !held.contains(row));
    if (row == null) return null;
    if (_span case final span? when span.row == row) return span;
    return (row: row, low: 0, high: ((current.total ?? 1) - 1) ~/ current.size);
  }

  LiveSearchRead<R>? _nextToFollow() {
    final span = _nextSpan;
    if (span == null) return null;
    final middle = (span.low + span.high) ~/ 2;
    final held = current._held[middle];
    if (held == null) {
      return LiveSearchRead._(index: middle, from: current.startOf(middle));
    }
    return LiveSearchRead._(
      among: {span.row, ...held.take(1)},
      from: 0,
      index: middle,
    );
  }

  /// Takes the answer to [read]: [rows] from its position on, of [total].
  LiveSearchRanges<R> answered(
    LiveSearchRead<R> read,
    List<R> rows, {
    required int total,
  }) {
    final among = read.among;
    if (among == null) {
      return LiveSearchRanges._(
        current.withRange(read._index!, rows, total: total),
        namesAtOnce: namesAtOnce,
        earlier: _earlier,
        belonging: _belonging,
        asking: _asking,
        followed: _followed,
        span: _span,
      );
    }
    if (read._index case final middle?) {
      return _narrowed(read, middle, rows, total: total);
    }
    final belonging = {..._belonging, ...among.intersection(rows.toSet())};
    final open = among.difference(belonging);
    final next = read.from + rows.length;
    final complete = open.isEmpty || rows.isEmpty || next >= total;
    return LiveSearchRanges._(
      current,
      namesAtOnce: namesAtOnce,
      earlier: complete
          ? _earlier?._where((row) => !open.contains(row))
          : _earlier,
      belonging: belonging,
      asking: complete ? null : LiveSearchRead._(among: among, from: next),
      followed: _followed,
    );
  }

  /// Takes which of the followed row and the first row of range [middle] comes
  /// first. The followed row is not in that range itself.
  LiveSearchRanges<R> _narrowed(
    LiveSearchRead<R> read,
    int middle,
    List<R> rows, {
    required int total,
  }) {
    final span = _nextSpan;
    if (span == null) return this;
    final earliest = rows.firstWhereOrNull(read.among!.contains);
    final next = read.from + rows.length;
    final more = earliest == null && rows.isNotEmpty && next < total;
    final low = earliest == span.row ? span.low : middle + 1;
    final high = earliest == span.row ? middle - 1 : span.high;
    // A row that is nowhere left the result.
    final gone = !more && (earliest == null || low > high);
    return LiveSearchRanges._(
      current,
      namesAtOnce: namesAtOnce,
      earlier: _earlier,
      belonging: _belonging,
      asking: more
          ? LiveSearchRead._(among: read.among, from: next, index: middle)
          : null,
      followed: gone ? _followed!.difference({span.row}) : _followed,
      span: more
          ? span
          : gone
          ? null
          : (row: span.row, low: low, high: high),
    );
  }

  /// What a list with [demand] may show once everything [wanted] was read, with
  /// what is far from it dropped. Without a [demand] no order has to wait.
  LiveSearchRanges<R> settled(Set<int> wanted, {SearchDemand? demand}) {
    if (_followed case final followed?) {
      return _showing(
        current.keeping({
          ...wanted,
          for (final MapEntry(key: index, value: rows) in current._held.entries)
            if (rows.any(followed.contains)) index,
        }),
      );
    }
    final now = current.keeping(wanted);
    final earlier = _earlier;
    if (earlier == null || demand == null) return _showing(now);

    final known = _known;
    final steady = earlier
        .keeping(wanted)
        ._only(
          (index, rows) => wanted.contains(index) || rows.every(known.contains),
        )
        ._where(known.contains);
    if (!_moves(steady, now, demand)) return _showing(now);

    final filled = steady._filledFrom(now);
    return LiveSearchRanges._(
      now,
      namesAtOnce: namesAtOnce,
      earlier: filled,
      belonging: {
        for (final row in filled._rows)
          if (known.contains(row)) row,
      },
    );
  }

  LiveSearchRanges<R> _showing(SearchRanges<R> ranges) =>
      LiveSearchRanges(ranges, namesAtOnce: namesAtOnce);

  Set<R> get _known => {..._belonging, ...current._rows};

  /// Whether showing [now] would move or hide a row of [steady]. Ranges are
  /// compared where both have them, as one run while they follow each other.
  static bool _moves<R>(
    SearchRanges<R> steady,
    SearchRanges<R> now,
    SearchDemand demand,
  ) {
    final shared = steady._held.keys
        .where(now._held.containsKey)
        .sorted((left, right) => left.compareTo(right));
    final runs = shared.splitBetween((left, right) => right != left + 1);
    for (final run in runs) {
      final before = [for (final index in run) ...steady._held[index]!];
      final after = [for (final index in run) ...now._held[index]!];
      final held = after.toSet();
      // A row that left further up pulls the first rows of this run into the
      // gap above it. That moves nothing the list shows.
      final kept = run.first == 0
          ? before
          : before
                .skipWhile(
                  (row) =>
                      !held.contains(row) && !demand.names(steady.idOf(row)),
                )
                .toList();
      if (kept.length > after.length) return true;
      for (final (index, row) in kept.indexed) {
        if (after[index] != row) return true;
      }
    }
    return false;
  }
}

/// One read a [LiveSearchRanges] needs: the rows from position [from] on, either
/// of the whole result or [among] some of its rows.
@immutable
final class LiveSearchRead<R> {
  const LiveSearchRead._({required this.from, this.among, this._index});

  final int from;

  /// The rows to ask about by name, or null to read the whole result. The answer
  /// may have other rows as well.
  final Set<R>? among;

  final int? _index;
}

extension<R> on SearchRanges<R> {
  Iterable<R> get _rows => _held.values.flattened;

  SearchRanges<R> _with(Map<int, List<R>> held, {int? total}) =>
      SearchRanges._(size, gapId, idOf, total ?? this.total, held);

  SearchRanges<R> _where(bool Function(R row) test) => _with({
    for (final MapEntry(:key, :value) in _held.entries)
      key: [
        for (final row in value)
          if (test(row)) row,
      ],
  });

  SearchRanges<R> _only(bool Function(int index, List<R> rows) test) => _with({
    for (final MapEntry(:key, :value) in _held.entries)
      if (test(key, value)) key: value,
  });

  /// These rows, with every other range as [now] has it. A row that moved into
  /// such a range stays where it is shown, so none is there twice.
  SearchRanges<R> _filledFrom(SearchRanges<R> now) {
    final shown = _rows.toSet();
    final held = {
      ..._held,
      for (final MapEntry(:key, :value) in now._held.entries)
        if (!_held.containsKey(key))
          key: [
            for (final row in value)
              if (!shown.contains(row)) row,
          ],
    };
    final last = held.keys.max;
    // The result may have become shorter than where these rows are shown. No read
    // could fill a gap past its end.
    for (var index = 0; index < last; index++) {
      if (!now._exists(index)) held.putIfAbsent(index, () => const []);
    }
    return _with(
      held,
      total: max(now.total!, startOf(last) + held[last]!.length),
    );
  }
}

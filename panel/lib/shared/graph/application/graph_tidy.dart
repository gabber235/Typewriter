import "package:typewriter_panel/typewriter_panel.dart";

/// The moves that tidy up [data], or [only] some of its elements.
///
/// A carrier goes as one card, with what lies on it. That is tidied on its own
/// first, and stays as it was when it would no longer lie on its carrier.
List<GraphMoveCommitPayload> graphTidied(
  GraphData data, {
  Set<GraphIdentifier>? only,
}) {
  final carriers = GraphCarriers(data.elements);
  final chosen = {
    for (final element in data.elements)
      if (element.takesFocus && (only?.contains(element.id) ?? true))
        element.id: element.place,
  };
  final tidy = GraphTidy(
    flowsDown: data.edges.any(
      (edge) =>
          edge.sourceSide == EdgeSide.bottom || edge.sourceSide == EdgeSide.top,
    ),
  );
  final holders = {
    for (final element in data.elements)
      element.id: carriers.holderOf(element.id),
  };

  /// The one of [among] that [id] is or lies on.
  GraphIdentifier? memberOf(
    GraphIdentifier id,
    Map<GraphIdentifier, GraphGridRect> among,
  ) {
    for (GraphIdentifier? at = id; at != null; at = holders[at]) {
      if (among.containsKey(at)) return at;
    }
    return null;
  }

  final moved = <GraphIdentifier, GraphGridRect>{};
  final levels = <GraphIdentifier?, Map<GraphIdentifier, GraphGridRect>>{};
  for (final MapEntry(key: id, value: place) in chosen.entries) {
    (levels[holders[id]] ??= {})[id] = place;
  }
  for (final MapEntry(key: holder, value: cards) in levels.entries) {
    final places = tidy.place(
      cards: cards,
      links: [
        for (final edge in data.edges)
          if ((memberOf(edge.source, cards), memberOf(edge.target, cards))
              case (final source?, final target?) when source != target)
            // Against the reading direction, the line leads to where it starts.
            if (edge.sourceSide case EdgeSide.top || EdgeSide.left)
              (target, source)
            else
              (source, target),
      ],
    );
    final ground = data.keyedElements[holder]?.place;
    if (ground != null && !places.values.every(ground.contains)) continue;
    moved.addAll(places);
  }

  (int, int) shiftOf(GraphIdentifier id) {
    final (x, y) = switch (holders[id]) {
      final holder? => shiftOf(holder),
      null => (0, 0),
    };
    final from = data.keyedElements[id]!.place;
    final to = moved[id] ?? from;
    return (x + to.x - from.x, y + to.y - from.y);
  }

  return [
    for (final element in data.elements)
      if (shiftOf(element.id) case (final dx, final dy) when (dx, dy) != (0, 0))
        GraphMoveCommitPayload(
          id: element.id,
          x: element.x + dx,
          y: element.y + dy,
        ),
  ];
}

/// Puts cards in the order in which their links go, with room between them.
///
/// Cards that hang together become one block. A block starts where nothing
/// leads to, each link goes at least one step on, and cards of one step keep
/// the order they had where the links leave a choice. The result starts at the
/// same corner as before, and a tidy page stays as it is.
final class GraphTidy {
  const GraphTidy({this.flowsDown = false});

  /// Whether links lead from top to bottom instead of from left to right.
  final bool flowsDown;

  /// Free cells between two steps, where the lines turn, and between two cards
  /// of one step.
  static const _between = 2;
  static const _beside = 1;

  /// Free cells between two blocks.
  static const _apart = 2;

  Map<GraphIdentifier, GraphGridRect> place({
    required Map<GraphIdentifier, GraphGridRect> cards,
    required Iterable<(GraphIdentifier, GraphIdentifier)> links,
  }) {
    final corner = cards.values.graphBounds;
    if (corner == null) return const {};
    final along = {
      for (final MapEntry(:key, :value) in cards.entries) key: _turn(value),
    };
    final next = <GraphIdentifier, Set<GraphIdentifier>>{};
    final previous = <GraphIdentifier, Set<GraphIdentifier>>{};
    for (final (from, to) in links) {
      if (from == to || !cards.containsKey(from) || !cards.containsKey(to)) {
        continue;
      }
      (next[from] ??= {}).add(to);
      (previous[to] ??= {}).add(from);
    }

    final placed = <GraphIdentifier, GraphGridRect>{};
    final origin = _turn(corner);
    var top = origin.y;
    for (final block in _blocks(along, next, previous)) {
      final stands = _placeBlock(block, along, next);
      final bounds = stands.values.graphBounds!;
      for (final MapEntry(:key, :value) in stands.entries) {
        placed[key] = _turn(
          value.translate(origin.x - bounds.x, top - bounds.y),
        );
      }
      top += bounds.height + _apart;
    }
    return {for (final id in cards.keys) id: placed[id]!};
  }

  GraphGridRect _turn(GraphGridRect card) => flowsDown
      ? GraphGridRect(
          x: card.y,
          y: card.x,
          width: card.height,
          height: card.width,
        )
      : card;

  /// What hangs together, from top to bottom.
  List<List<GraphIdentifier>> _blocks(
    Map<GraphIdentifier, GraphGridRect> cards,
    Map<GraphIdentifier, Set<GraphIdentifier>> next,
    Map<GraphIdentifier, Set<GraphIdentifier>> previous,
  ) {
    final left = cards.keys.sorted(
      (a, b) => _readingOrder(cards[a]!, cards[b]!),
    );
    final seen = <GraphIdentifier>{};
    final blocks = <List<GraphIdentifier>>[];
    for (final start in left) {
      if (!seen.add(start)) continue;
      final block = [start];
      for (var i = 0; i < block.length; i++) {
        for (final other in [...?next[block[i]], ...?previous[block[i]]]) {
          if (seen.add(other)) block.add(other);
        }
      }
      blocks.add(block.sorted((a, b) => _readingOrder(cards[a]!, cards[b]!)));
    }
    return blocks;
  }

  static int _readingOrder(GraphGridRect a, GraphGridRect b) =>
      a.y != b.y ? a.y.compareTo(b.y) : a.x.compareTo(b.x);

  Map<GraphIdentifier, GraphGridRect> _placeBlock(
    List<GraphIdentifier> block,
    Map<GraphIdentifier, GraphGridRect> cards,
    Map<GraphIdentifier, Set<GraphIdentifier>> next,
  ) {
    final onward = _withoutCircles(block, cards, next);
    final steps = _steps(block, onward);
    final leads = <GraphIdentifier, List<GraphIdentifier>>{};
    for (final MapEntry(key: from, value: targets) in onward.entries) {
      for (final to in targets) {
        (leads[to] ??= []).add(from);
      }
    }

    final placed = <GraphIdentifier, GraphGridRect>{};
    var x = 0;
    for (final step in steps) {
      double middle(GraphIdentifier id) {
        final from = (leads[id] ?? const <GraphIdentifier>[])
            .map((lead) => placed[lead]?.center.dy)
            .nonNulls;
        return from.isEmpty ? double.nan : from.average;
      }

      // Without a card before it, it keeps its place among the others.
      final wanted = {for (final id in step) id: middle(id)};
      final order = step.sorted((a, b) {
        final one = wanted[a]!;
        final other = wanted[b]!;
        final byLinks = one.isNaN || other.isNaN ? 0 : one.compareTo(other);
        return byLinks != 0 ? byLinks : _readingOrder(cards[a]!, cards[b]!);
      });
      _placeStep(order, cards, wanted, x, placed);
      x += step.map((id) => cards[id]!.width).max + _between;
    }
    return placed;
  }

  /// Puts the cards of one step below each other, each as near to the middle of
  /// what leads to it as the others leave.
  void _placeStep(
    List<GraphIdentifier> order,
    Map<GraphIdentifier, GraphGridRect> cards,
    Map<GraphIdentifier, double> wanted,
    int x,
    Map<GraphIdentifier, GraphGridRect> placed,
  ) {
    // Cards that push each other stand as one pile around what they want.
    final piles = <({List<GraphIdentifier> cards, int height, double top})>[];
    for (final id in order) {
      final height = cards[id]!.height;
      final middle = wanted[id]!;
      var pile = (
        cards: [id],
        height: height,
        top: middle.isNaN
            ? (piles.isEmpty
                  ? 0.0
                  : piles.last.top + piles.last.height + _beside)
            : middle - height / 2,
      );
      while (piles.isNotEmpty &&
          pile.top < piles.last.top + piles.last.height + _beside) {
        final above = piles.removeLast();
        final weight = above.cards.length + pile.cards.length;
        final fits = pile.top - above.height - _beside;
        pile = (
          cards: [...above.cards, ...pile.cards],
          height: above.height + _beside + pile.height,
          top:
              (above.top * above.cards.length + fits * pile.cards.length) /
              weight,
        );
      }
      piles.add(pile);
    }
    int? free;
    for (final pile in piles) {
      var y = pile.top.floor();
      if (free != null) y = max(y, free);
      for (final id in pile.cards) {
        final card = cards[id]!;
        placed[id] = GraphGridRect(
          x: x,
          y: y,
          width: card.width,
          height: card.height,
        );
        y += card.height + _beside;
      }
      free = y;
    }
  }

  /// The links without those that lead back to a card on the way to them.
  Map<GraphIdentifier, Set<GraphIdentifier>> _withoutCircles(
    List<GraphIdentifier> block,
    Map<GraphIdentifier, GraphGridRect> cards,
    Map<GraphIdentifier, Set<GraphIdentifier>> next,
  ) {
    final onward = <GraphIdentifier, Set<GraphIdentifier>>{};
    final done = <GraphIdentifier>{};
    final open = <GraphIdentifier>{};
    final reached = {for (final id in block) ...?next[id]};
    void visit(GraphIdentifier start) {
      final way = [(start, _ordered(next[start], cards).iterator)];
      open.add(start);
      while (way.isNotEmpty) {
        final (id, targets) = way.last;
        if (!targets.moveNext()) {
          open.remove(id);
          done.add(id);
          way.removeLast();
          continue;
        }
        final to = targets.current;
        if (open.contains(to)) continue;
        (onward[id] ??= {}).add(to);
        if (done.contains(to)) continue;
        open.add(to);
        way.add((to, _ordered(next[to], cards).iterator));
      }
    }

    // Where nothing leads to is where a creator starts to read.
    for (final id in block) {
      if (!reached.contains(id)) visit(id);
    }
    for (final id in block.sorted(
      (a, b) => cards[a]!.x.compareTo(cards[b]!.x),
    )) {
      if (!done.contains(id)) visit(id);
    }
    return onward;
  }

  static List<GraphIdentifier> _ordered(
    Set<GraphIdentifier>? ids,
    Map<GraphIdentifier, GraphGridRect> cards,
  ) => (ids ?? const <GraphIdentifier>{}).sorted(
    (a, b) => _readingOrder(cards[a]!, cards[b]!),
  );

  /// The cards by the longest way that leads to them.
  static List<List<GraphIdentifier>> _steps(
    List<GraphIdentifier> block,
    Map<GraphIdentifier, Set<GraphIdentifier>> onward,
  ) {
    final waits = {for (final id in block) id: 0};
    for (final targets in onward.values) {
      for (final to in targets) {
        waits[to] = waits[to]! + 1;
      }
    }
    final step = {for (final id in block) id: 0};
    final ready = [
      for (final id in block)
        if (waits[id] == 0) id,
    ];
    for (var i = 0; i < ready.length; i++) {
      final id = ready[i];
      for (final to in onward[id] ?? const <GraphIdentifier>{}) {
        step[to] = max(step[to]!, step[id]! + 1);
        waits[to] = waits[to]! - 1;
        if (waits[to] == 0) ready.add(to);
      }
    }
    final steps = [
      for (var i = 0; i <= step.values.max; i++) <GraphIdentifier>[],
    ];
    for (final id in block) {
      steps[step[id]!].add(id);
    }
    return steps;
  }
}

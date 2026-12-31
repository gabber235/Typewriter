import "package:typewriter_panel/typewriter_panel.dart";

/// Where a group stands: its column, counted in slots, and its first row.
@immutable
final class ServicesPlace {
  const ServicesPlace(this.slot, this.row);

  final int slot;
  final int row;

  @override
  bool operator ==(Object other) =>
      other is ServicesPlace && other.slot == slot && other.row == row;

  @override
  int get hashCode => Object.hash(slot, row);

  @override
  String toString() => "ServicesPlace($slot, $row)";
}

/// Places the groups of a [ServicesOverview] and leads the lines between them.
///
/// A realm stands on top of the servers that play its content. Every column is
/// one slot wide, with an empty lane beside it, so a line always finds a way
/// that crosses no card.
///
/// Groups that stood in [previous] keep their column, and only go down as far
/// as a group that grew above them needs. New groups take the first free place.
@immutable
final class ServicesLayout {
  const ServicesLayout._({
    required this.places,
    required this.rects,
    required this.captions,
    required this.paths,
  });

  factory ServicesLayout.place(
    ServicesOverview overview, {
    required bool narrow,
    Map<String, ServicesPlace> previous = const {},
  }) {
    final blocks = {
      for (final group in overview.groups)
        group.id: _Block(group, rows: narrow ? null : _mostRows),
    };
    final places = _placeBlocks(blocks, previous, narrow: narrow);
    final rects = <String, GraphGridRect>{};
    final captions = <ServicesGroupKind, GraphGridRect>{};
    for (final MapEntry(key: id, value: block) in blocks.entries) {
      final place = places[id]!;
      GraphGridRect there(GraphGridRect rect) => GraphGridRect(
        x: rect.x + place.slot * slotWidth,
        y: rect.y + place.row,
        width: rect.width,
        height: rect.height,
      );
      if (block.caption case final caption?) {
        captions[block.group.kind] = there(caption);
      }
      for (final (index, card) in block.group.cards.indexed) {
        final rect = there(block.cards[index]);
        rects[card.id.id] = rect;
        for (final (row, part) in card.parts.indexed) {
          rects[part.id] = GraphGridRect(
            x: rect.x,
            y: rect.y + headHeight + row * partHeight,
            width: rect.width,
            height: partHeight,
          );
        }
      }
    }
    return ServicesLayout._(
      places: places,
      rects: rects,
      captions: captions,
      paths: {
        for (final link in overview.links)
          link.engine.id: _lead(
            from: rects[link.source.id]!,
            to: rects[link.host.id]!,
            engine: rects[link.engine.id]!,
            together: blocks.values.any(
              (block) =>
                  block.group.cards.first.id == link.source &&
                  block.group.cards.any((card) => card.id == link.host),
            ),
          ),
      },
    );
  }

  /// All sizes are in cells of the graph.
  static const cardWidth = 13;
  static const headHeight = 3;
  static const partHeight = 2;
  static const captionHeight = 3;

  /// A card, the step it stands in below a realm, and the lane beside it.
  static const slotWidth = cardWidth + 3;
  static const _apart = 3;
  static const _mostRows = 5;
  static const _mostLooseRows = 8;

  final Map<String, ServicesPlace> places;

  /// Where every card and every part of one stands, by its identifier.
  final Map<String, GraphGridRect> rects;
  final Map<ServicesGroupKind, GraphGridRect> captions;

  /// The corners of the line to each engine, by the identifier of the engine.
  final Map<String, List<Offset>> paths;

  static Map<String, ServicesPlace> _placeBlocks(
    Map<String, _Block> blocks,
    Map<String, ServicesPlace> previous, {
    required bool narrow,
  }) {
    final placed = <String, ServicesPlace>{};
    int freeRow(_Block block, int slot, int from) {
      var row = from;
      for (var moved = true; moved;) {
        moved = false;
        for (final MapEntry(key: id, value: place) in placed.entries) {
          final other = blocks[id]!;
          final beside =
              slot >= place.slot + other.slots ||
              place.slot >= slot + block.slots;
          if (beside ||
              row >= place.row + other.height + _apart ||
              place.row >= row + block.height + _apart) {
            continue;
          }
          row = place.row + other.height + _apart;
          moved = true;
        }
      }
      return row;
    }

    final kept =
        [
          for (final id in blocks.keys)
            if (previous[id] case final place?) (id, place),
        ]..sort((a, b) {
          final rows = a.$2.row.compareTo(b.$2.row);
          return rows != 0 ? rows : a.$2.slot.compareTo(b.$2.slot);
        });
    for (final (id, place) in kept) {
      placed[id] = ServicesPlace(
        place.slot,
        freeRow(blocks[id]!, place.slot, place.row),
      );
    }

    final area = blocks.values.fold(
      0,
      (sum, block) => sum + block.slots * slotWidth * (block.height + _apart),
    );
    // About as wide as a page is.
    final across = narrow
        ? 1
        : [
            (sqrt(area * 1.7) / slotWidth).ceil(),
            for (final block in blocks.values) block.slots,
            for (final MapEntry(key: id, value: place) in placed.entries)
              place.slot + blocks[id]!.slots,
          ].max;
    for (final MapEntry(key: id, value: block) in blocks.entries) {
      if (placed.containsKey(id)) continue;
      ServicesPlace? best;
      for (var slot = 0; slot <= across - block.slots; slot++) {
        final row = freeRow(block, slot, 0);
        if (best == null || row < best.row) best = ServicesPlace(slot, row);
      }
      placed[id] = best!;
    }
    return placed;
  }

  /// Lines of one kind have equally many corners, so they glide along when
  /// their ends move. One between two groups goes around above everything.
  static List<Offset> _lead({
    required GraphGridRect from,
    required GraphGridRect to,
    required GraphGridRect engine,
    required bool together,
  }) {
    final end = Offset(
      to.x.toDouble(),
      // An engine without a host has no row of its own.
      engine == to ? to.y + headHeight / 2 : engine.y + 0.82,
    );
    if (together) {
      final trunk = from.x + 0.5;
      final bottom = (from.y + from.height).toDouble();
      final lane = to.x - 0.5;
      return [
        Offset(trunk, bottom),
        Offset(trunk, bottom + 0.5),
        Offset(lane, bottom + 0.5),
        Offset(lane, end.dy),
        end,
      ];
    }
    final start = Offset(
      (from.x + from.width).toDouble(),
      from.y + headHeight / 2,
    );
    double laneAfter(int x) =>
        (((x ~/ slotWidth) + 1) * slotWidth - 1).toDouble();
    final out = laneAfter(from.x);
    final into = laneAfter(to.x) - slotWidth;
    if (out == into) {
      return [
        start,
        Offset(out, start.dy),
        Offset(out, end.dy),
        Offset(out, end.dy),
        end,
      ];
    }
    return [
      start,
      Offset(out, start.dy),
      Offset(out, -1),
      Offset(into, -1),
      Offset(into, end.dy),
      end,
    ];
  }
}

/// The cards of one group around its own corner.
final class _Block {
  _Block(this.group, {required int? rows}) {
    final cards = group.cards;
    if (group.kind == ServicesGroupKind.realm) {
      final head = _heightOf(cards.first);
      this.cards.add(_card(0, 0, head));
      _columns(cards.skip(1).toList(), x: 1, y: head + 1, rows: rows);
    } else {
      caption = GraphGridRect(
        x: 0,
        y: 0,
        width: ServicesLayout.cardWidth,
        height: ServicesLayout.captionHeight,
      );
      _columns(
        cards,
        x: 0,
        y: ServicesLayout.captionHeight,
        rows: rows == null ? null : ServicesLayout._mostLooseRows,
      );
    }
  }

  final ServicesGroup group;
  final List<GraphGridRect> cards = [];
  GraphGridRect? caption;

  late final int slots =
      cards.map((card) => card.x ~/ ServicesLayout.slotWidth).max + 1;
  late final int height = cards.map((card) => card.y + card.height).max;

  static int _heightOf(ServicesCard card) =>
      ServicesLayout.headHeight + card.parts.length * ServicesLayout.partHeight;

  static GraphGridRect _card(int x, int y, int height) => GraphGridRect(
    x: x,
    y: y,
    width: ServicesLayout.cardWidth,
    height: height,
  );

  /// Fills one column after the other, so a new card moves none.
  void _columns(
    List<ServicesCard> list, {
    required int x,
    required int y,
    required int? rows,
  }) {
    var top = y;
    for (final (index, card) in list.indexed) {
      final column = rows == null ? 0 : index ~/ rows;
      if (rows != null && index % rows == 0) top = y;
      cards.add(
        _card(x + column * ServicesLayout.slotWidth, top, _heightOf(card)),
      );
      top += _heightOf(card) + 1;
    }
  }
}

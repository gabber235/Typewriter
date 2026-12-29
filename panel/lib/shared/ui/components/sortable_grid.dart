import "dart:ui" as ui;

import "package:typewriter_panel/typewriter_panel.dart";

/// Cards of one size in rows, which a person can put in another order by
/// dragging one or from the keyboard.
///
/// While a card is held over the others they open a gap where it would land,
/// and its own place stays as it is.
///
/// Whatever changes, a drop, a sort, a search or the width of the page, a card
/// glides along its row. One that comes, goes or changes rows fades, so that
/// nothing crosses the page. When other cards take their place, all fade.
///
/// The cards bring their own drag, whose data is a [T].
class SortableGrid<T extends Object> extends StatefulWidget {
  const SortableGrid({
    required this.keys,
    required this.builder,
    required this.extent,
    required this.aspectRatio,
    required this.spacing,
    required this.onMove,
    this.dragged,
    this.padding = EdgeInsets.zero,
    this.scrolls = true,
    super.key,
  });

  /// Which card is which, in order.
  final List<Key> keys;
  final IndexedWidgetBuilder builder;

  /// How wide a card is. Cards only get smaller where not even two fit beside
  /// each other.
  final double extent;
  final double aspectRatio;
  final double spacing;
  final EdgeInsets padding;

  /// Whether it scrolls by itself, or is as high as its cards.
  final bool scrolls;

  /// Moves the card at one place to another, counted without the card itself.
  /// Null while the order cannot change.
  final void Function(int from, int to)? onMove;

  /// Which card a drag holds and where the pointer is, or null for one that is
  /// not of these cards.
  final ({int from, Offset pointer})? Function(T data)? dragged;

  @override
  State<SortableGrid<T>> createState() => _SortableGridState<T>();
}

/// Where cards stand in a [SortableGrid].
@immutable
final class _Places {
  const _Places(this.columns, this.card, this.spacing);

  factory _Places.within(
    double room, {
    required double extent,
    required double aspectRatio,
    required double spacing,
  }) {
    final fitting = ((room + spacing) / (extent + spacing)).floor();
    final half = (room - spacing) / 2;
    final columns = fitting < 2 && half >= extent * 0.7 ? 2 : max(1, fitting);
    final width = max<double>(
      0,
      min(extent, (room - (columns - 1) * spacing) / columns),
    );
    return _Places(columns, Size(width, width / aspectRatio), spacing);
  }

  final int columns;
  final Size card;
  final double spacing;

  double get width => columns * card.width + (columns - 1) * spacing;

  int rowOf(int place) => place ~/ columns;

  Offset at(int place) => Offset(
    (place % columns) * (card.width + spacing),
    (place ~/ columns) * (card.height + spacing),
  );

  /// Between which two of [count] cards [point] lies: the number of cards
  /// before it.
  int gapAt(Offset point, int count) {
    final row = max(0, (point.dy / (card.height + spacing)).floor());
    final column = (point.dx / (card.width + spacing)).round();
    return min(count, row * columns + column.clamp(0, columns));
  }

  @override
  bool operator ==(Object other) =>
      other is _Places &&
      other.columns == columns &&
      other.card == card &&
      other.spacing == spacing;

  @override
  int get hashCode => Object.hash(columns, card, spacing);
}

class _SortableGridState<T extends Object> extends State<SortableGrid<T>>
    with SingleTickerProviderStateMixin {
  final _scroll = ScrollController();
  final _grid = GlobalKey();
  EdgeDraggingAutoScroller? _edges;
  _Places? _placed;
  _Places get _places => _placed!;

  final _picture = GlobalKey();
  final _cards = <Key, _GlidesToPlaceState>{};

  /// How far the cards that left have faded, and what they looked like.
  late final _fading = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 160),
    value: 1,
  );
  _Left? _left;

  /// The cards that were not there before the last change.
  var _arrived = const <Key>{};

  /// Whether the last change showed other cards instead of moving these.
  var _others = false;

  /// The card a person let go of, which stays above the others on its way.
  final _raised = ValueNotifier<Key?>(null);

  /// The card held over the others, and the gap it would land in.
  ({int from, int gap})? _over;

  /// The drag over the cards. They can move under it when it scrolls them.
  T? _held;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_held case final data?) _hover(data);
    });
    _fading.addStatusListener((status) {
      if (!status.isCompleted) return;
      _arrived = const {};
      _forgetLeft();
    });
  }

  @override
  void didUpdateWidget(SortableGrid<T> old) {
    super.didUpdateWidget(old);
    if (listEquals(old.keys, widget.keys)) return;
    final before = old.keys.toSet();
    final now = widget.keys.toSet();
    _arrived = now.difference(before);
    _others = _arrived.length + before.difference(now).length > 1;
    _over = null;
    _keepLeaving(_places);
  }

  /// Keeps a picture of the cards that are elsewhere in [next], to fade it out
  /// where they were.
  void _keepLeaving(_Places next) {
    _forgetLeft();
    if (MediaQuery.disableAnimationsOf(context)) return;
    final picture = _picture.currentContext?.findRenderObject() as _Pictured?;
    if (picture == null) return;
    final leaving = [
      for (final MapEntry(:key, value: card) in _cards.entries)
        if (!card.isInHand && !_stays(key, card, next))
          ?card.placeWithin(picture),
    ];
    final image = leaving.isEmpty ? null : picture.imageOf(context);
    _left = image == null ? null : _Left(image, leaving);
    if (_left != null || _arrived.isNotEmpty) {
      unawaited(_fading.forward(from: 0));
    }
  }

  /// Whether the card stays where it is in [next], or glides along its row.
  bool _stays(Key key, _GlidesToPlaceState card, _Places next) {
    final index = widget.keys.indexOf(key);
    if (index < 0) return false;
    final place = next.at(_shownAt(index));
    return _others
        ? place == card.widget.shown
        : place.dy == card.widget.shown.dy;
  }

  void _forgetLeft() {
    _left?.image.dispose();
    _left = null;
  }

  void _openGap(({int from, int gap})? over) {
    if (over == _over) return;
    setState(() {
      _over = over;
      _others = false;
      _keepLeaving(_places);
    });
  }

  @override
  void dispose() {
    _fading.dispose();
    _raised.dispose();
    _forgetLeft();
    _edges?.stopAutoScroll();
    _scroll.dispose();
    super.dispose();
  }

  void _hover(T data) {
    final drag = widget.dragged?.call(data);
    final box = _grid.currentContext?.findRenderObject() as RenderBox?;
    if (drag == null || box == null) return _leave();
    final scrolled = _scroll.hasClients ? _scroll.offset : 0.0;
    final point =
        box.globalToLocal(drag.pointer) +
        Offset(0, scrolled) -
        widget.padding.topLeft;
    final over = (
      from: drag.from,
      gap: _places.gapAt(point, widget.keys.length),
    );
    _openGap(over);
    if (_scroll.hasClients) {
      final scrollable = Scrollable.maybeOf(
        _scroll.position.context.notificationContext!,
      );
      if (scrollable != null) {
        _edges ??= EdgeDraggingAutoScroller(scrollable, velocityScalar: 30);
        _edges!.startAutoScrollIfNecessary(
          Rect.fromCenter(center: drag.pointer, width: 1, height: 120),
        );
      }
    }
  }

  void _follow(T data) {
    _held = data;
    // The source tells where the pointer is right after this.
    scheduleMicrotask(() {
      if (mounted && _held == data) _hover(data);
    });
  }

  void _leave() {
    _held = null;
    _edges?.stopAutoScroll();
    _openGap(null);
  }

  void _drop(T data) {
    _hover(data);
    final over = _over;
    _leave();
    if (over == null || !_moves(over)) return;
    widget.onMove?.call(
      over.from,
      over.gap > over.from ? over.gap - 1 : over.gap,
    );
  }

  /// A gap on either side of the card itself is where it already is.
  bool _moves(({int from, int gap}) over) =>
      over.gap != over.from && over.gap != over.from + 1;

  /// Where the card at [index] is shown, which is one further behind the gap.
  int _shownAt(int index) => switch (_over) {
    final over? when _moves(over) && index >= over.gap => index + 1,
    _ => index,
  };

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final room = constraints.maxWidth - widget.padding.horizontal;
      final places = _Places.within(
        room,
        extent: widget.extent,
        aspectRatio: widget.aspectRatio,
        spacing: widget.spacing,
      );
      if (_placed case final before? when before.columns != places.columns) {
        _keepLeaving(places);
      }
      _placed = places;
      final grid = _Cards(
        raised: _raised,
        keys: widget.keys,
        key: _grid,
        controller: widget.scrolls ? _scroll : null,
        shrinkWrap: !widget.scrolls,
        physics: widget.scrolls ? null : const NeverScrollableScrollPhysics(),
        padding:
            widget.padding +
            EdgeInsets.only(right: max(0, room - places.width)),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: places.columns,
          childAspectRatio: widget.aspectRatio,
          mainAxisSpacing: widget.spacing,
          crossAxisSpacing: widget.spacing,
        ),
        itemCount: widget.keys.length,
        findChildIndexCallback: (key) {
          final index = widget.keys.indexOf(key);
          return index < 0 ? null : index;
        },
        itemBuilder: (context, index) => _GlidesToPlace(
          key: widget.keys[index],
          rest: places.at(index),
          shown: places.at(_shownAt(index)),
          card: places.card,
          glides: !_others,
          raised: _raised,
          arrives: _arrived.contains(widget.keys[index]),
          mounted: _cards,
          child: _moving(index, widget.builder(context, index)),
        ),
      );
      final page = CustomPaint(
        painter: _PaintsLeft(_fading, () => _left),
        child: _Picture(key: _picture, child: grid),
      );
      if (widget.onMove == null || widget.dragged == null) return page;
      return DragTarget<T>(
        onWillAcceptWithDetails: (details) =>
            widget.dragged!(details.data) != null,
        onMove: (details) => _follow(details.data),
        onLeave: (_) => _leave(),
        onAcceptWithDetails: (details) => _drop(details.data),
        builder: (context, _, _) => page,
      );
    },
  );

  Widget _moving(int index, Widget card) {
    final move = widget.onMove;
    return RegisteredActionShortcuts(
      shortcuts: [
        if (move != null && widget.keys.length > 1) ...[
          ActionShortcut(
            command: FieldCommands.moveEarlier,
            priority: 0,
            onInvoke: (_) {
              if (index > 0) move(index, index - 1);
            },
          ),
          ActionShortcut(
            command: FieldCommands.moveLater,
            priority: 0,
            onInvoke: (_) {
              if (index < widget.keys.length - 1) move(index, index + 1);
            },
          ),
        ],
      ],
      child: card,
    );
  }
}

/// Tells the place around a card that a person let go of it, with its top left
/// corner on the screen. It goes on from there instead of from where it was.
class CardLetGo extends Notification {
  const CardLetGo(this.corner);

  final Offset corner;
}

/// The cards in their rows, with [raised] painted above the others.
class _Cards extends GridView {
  _Cards({
    required this.raised,
    required this.keys,
    required super.gridDelegate,
    required super.itemBuilder,
    super.itemCount,
    super.findChildIndexCallback,
    super.controller,
    super.shrinkWrap,
    super.physics,
    super.padding,
    super.key,
  }) : super.builder();

  final ValueNotifier<Key?> raised;
  final List<Key> keys;

  @override
  Widget buildChildLayout(BuildContext context) => _CardsSliver(
    raised: raised,
    keys: keys,
    delegate: childrenDelegate,
    gridDelegate: gridDelegate,
  );
}

class _CardsSliver extends SliverGrid {
  const _CardsSliver({
    required this.raised,
    required this.keys,
    required super.delegate,
    required super.gridDelegate,
  });

  final ValueNotifier<Key?> raised;
  final List<Key> keys;

  @override
  RenderSliverGrid createRenderObject(BuildContext context) =>
      _RenderCardsSliver(
        raised: raised,
        keys: keys,
        childManager: context as SliverMultiBoxAdaptorElement,
        gridDelegate: gridDelegate,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderCardsSliver renderObject,
  ) {
    super.updateRenderObject(context, renderObject);
    renderObject.keys = keys;
  }
}

class _RenderCardsSliver extends RenderSliverGrid {
  _RenderCardsSliver({
    required this.raised,
    required this.keys,
    required super.childManager,
    required super.gridDelegate,
  });

  final ValueNotifier<Key?> raised;
  List<Key> keys;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    raised.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    raised.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final raised = switch (this.raised.value) {
      final key? => keys.indexOf(key),
      null => -1,
    };
    if (raised < 0) return super.paint(context, offset);
    RenderBox? last;
    void paintCard(RenderBox card) {
      final top = childMainAxisPosition(card);
      if (top >= constraints.remainingPaintExtent ||
          top + paintExtentOf(card) <= 0) {
        return;
      }
      context.paintChild(
        card,
        offset + Offset(childCrossAxisPosition(card), top),
      );
    }

    for (var card = firstChild; card != null; card = childAfter(card)) {
      indexOf(card) == raised ? last = card : paintCard(card);
    }
    if (last != null) paintCard(last);
  }
}

/// What the cards that are elsewhere now looked like where they were.
class _Left {
  _Left(this.image, this.places);

  final ui.Image image;
  final List<Rect> places;
}

class _PaintsLeft extends CustomPainter {
  _PaintsLeft(this.fading, this.left) : super(repaint: fading);

  final Animation<double> fading;
  final _Left? Function() left;

  @override
  void paint(Canvas canvas, Size size) {
    final left = this.left();
    if (left == null) return;
    final scale = left.image.width / size.width;
    final paint = Paint()..filterQuality = FilterQuality.medium;
    paint.color = paint.color.withValues(alpha: 1 - fading.value);
    for (final place in left.places) {
      final seen = place.intersect(Offset.zero & size);
      if (seen.isEmpty) continue;
      canvas.drawImageRect(
        left.image,
        Rect.fromLTRB(
          seen.left * scale,
          seen.top * scale,
          seen.right * scale,
          seen.bottom * scale,
        ),
        seen,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_PaintsLeft old) => true;
}

/// A child whose last painted frame can be kept as an image.
class _Picture extends SingleChildRenderObjectWidget {
  const _Picture({required Widget super.child, super.key});

  @override
  RenderObject createRenderObject(BuildContext context) => _Pictured();
}

class _Pictured extends RenderRepaintBoundary {
  /// The frame on the screen now, also when the next one is already on its way.
  ui.Image? imageOf(BuildContext context) => switch (layer) {
    final OffsetLayer shown when hasSize && !size.isEmpty => shown.toImageSync(
      Offset.zero & size,
      pixelRatio: MediaQuery.devicePixelRatioOf(context),
    ),
    _ => null,
  };
}

/// Paints [child], which is laid out at [rest], where it is on its way to
/// [shown].
class _GlidesToPlace extends StatefulWidget {
  const _GlidesToPlace({
    required this.rest,
    required this.shown,
    required this.card,
    required this.glides,
    required this.raised,
    required this.arrives,
    required this.mounted,
    required this.child,
    super.key,
  });

  final Offset rest;
  final Offset shown;
  final Size card;

  /// Whether it goes along its row to where it belongs, or fades there.
  final bool glides;

  /// Holds the key of the card that is painted above the others.
  final ValueNotifier<Key?> raised;

  /// Whether it was not among the cards before.
  final bool arrives;

  /// The cards that are built, by key.
  final Map<Key, _GlidesToPlaceState> mounted;
  final Widget child;

  @override
  State<_GlidesToPlace> createState() => _GlidesToPlaceState();
}

class _GlidesToPlaceState extends State<_GlidesToPlace>
    with TickerProviderStateMixin {
  late final _way = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
    value: 1,
  );
  late final _seen = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 200),
    value: 1,
  );
  late var _from = widget.shown;
  var _letGo = false;

  /// Whether it is on its way from where a person let go of it.
  bool get isInHand => _letGo && _way.isAnimating;

  Offset _onTheWayTo(Offset shown) =>
      Offset.lerp(_from, shown, Curves.easeOutCubic.transform(_way.value))!;

  @override
  void initState() {
    super.initState();
    widget.mounted[widget.key!] = this;
    _way.addStatusListener((status) {
      if (status.isCompleted) _lower();
    });
  }

  void _lower() {
    if (widget.raised.value == widget.key) widget.raised.value = null;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.arrives && _seen.isCompleted) _appear();
  }

  @override
  void didUpdateWidget(_GlidesToPlace old) {
    super.didUpdateWidget(old);
    if (old.shown == widget.shown) return;
    if (isInHand) {
      _goOnFrom(_onTheWayTo(old.shown), letGo: true);
    } else if (!widget.glides ||
        old.shown.dy != widget.shown.dy ||
        old.card != widget.card) {
      _from = widget.shown;
      _way.value = 1;
      if (old.card == widget.card) _appear();
    } else {
      _goOnFrom(_onTheWayTo(old.shown));
    }
  }

  void _appear() {
    if (MediaQuery.disableAnimationsOf(context)) return;
    unawaited(_seen.forward(from: 0));
  }

  void _goOnFrom(Offset place, {bool letGo = false}) {
    _letGo = letGo;
    _from = place;
    if (MediaQuery.disableAnimationsOf(context)) {
      _way.value = 1;
    } else {
      unawaited(_way.forward(from: 0));
    }
  }

  bool _onLetGo(CardLetGo card) {
    final box = context.findRenderObject()! as RenderBox;
    widget.raised.value = widget.key;
    setState(
      () =>
          _goOnFrom(widget.rest + box.globalToLocal(card.corner), letGo: true),
    );
    return true;
  }

  /// Where it is painted now, in [picture].
  Rect? placeWithin(RenderBox picture) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.attached || !box.hasSize) return null;
    return MatrixUtils.transformRect(
      box.getTransformTo(picture),
      (_onTheWayTo(widget.shown) - widget.rest) & box.size,
    );
  }

  @override
  void dispose() {
    if (widget.mounted[widget.key!] == this) {
      widget.mounted.remove(widget.key);
    }
    _way.dispose();
    _seen.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => NotificationListener<CardLetGo>(
    onNotification: _onLetGo,
    child: FadeTransition(
      opacity: _seen.drive(CurveTween(curve: Curves.easeOut)),
      child: AnimatedBuilder(
        animation: _way,
        child: widget.child,
        builder: (context, child) => Transform.translate(
          offset: _onTheWayTo(widget.shown) - widget.rest,
          child: child,
        ),
      ),
    ),
  );
}

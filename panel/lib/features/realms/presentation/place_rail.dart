import "package:typewriter_panel/typewriter_panel.dart";

/// One thing on a [PlaceRail]: [wanted] wide, or as little as [least].
@immutable
class RailItem {
  const RailItem({
    required this.key,
    required this.wanted,
    required this.least,
    required this.child,
  });

  /// What it is. It glides along when it gets another place on the rail.
  final Object key;
  final double wanted;
  final double least;
  final Widget child;
}

/// The widths of [items] in [room]. Long ones give way first, down to their
/// least, so a short name is never cut off for a long one.
List<double> railWidths(
  List<({double wanted, double least})> items,
  double room,
) {
  double total(double cap) => items
      .map((it) => clampDouble(cap, it.least, max(it.least, it.wanted)))
      .sum;
  final widest = items.map((it) => it.wanted).maxOrNull ?? 0;
  var cap = widest;
  if (total(widest) > room) {
    var low = 0.0;
    for (var step = 0; step < 20; step++) {
      final middle = (low + cap) / 2;
      total(middle) > room ? cap = middle : low = middle;
    }
    cap = low;
  }
  return [
    for (final it in items)
      clampDouble(cap, it.least, max(it.least, it.wanted)).floorToDouble(),
  ];
}

/// A row whose items glide to their places. One that comes fades in where it
/// will stand, and one that goes fades out while the others close up. What does
/// not fit can be scrolled, and [current] comes into view by itself. [end]
/// follows the last item and stays in view while they are scrolled.
class PlaceRail extends StatefulWidget {
  const PlaceRail({
    required this.items,
    required this.height,
    this.current,
    this.end,
    super.key,
  });

  final List<RailItem> items;
  final double height;
  final RailItem? end;

  /// The key of the item a person is at.
  final Object? current;

  static const gap = 4.0;

  @override
  State<PlaceRail> createState() => PlaceRailState();
}

class PlaceRailState extends State<PlaceRail> {
  static const _glide = Duration(milliseconds: 280);
  static const _leave = Duration(milliseconds: 90);

  final _scroll = ScrollController();
  final _row = GlobalKey();

  /// Where each item stands, from the left.
  var _places = <Object, ({double left, double width})>{};
  var _items = <RailItem>[];

  /// Those that fade out, with where they stood.
  final _leaving = <Object, ({RailItem item, double left, double width})>{};
  double? _all;
  bool _started = false;

  /// The item under the global [at], or null beside them.
  Object? itemAt(Offset at) {
    final box = _row.currentContext?.findRenderObject();
    if (box is! RenderBox) return null;
    final x = box.globalToLocal(at).dx;
    for (final MapEntry(:key, value: place) in _places.entries) {
      if (x >= place.left - PlaceRail.gap / 2 &&
          x < place.left + place.width + PlaceRail.gap / 2) {
        return key;
      }
    }
    return null;
  }

  @override
  void didUpdateWidget(PlaceRail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.current != widget.current) _showCurrent();
  }

  void _showCurrent() => WidgetsBinding.instance.addPostFrameCallback((_) {
    final place = _places[widget.current];
    if (!mounted || place == null || !_scroll.hasClients) return;
    final position = _scroll.position;
    final view = position.viewportDimension;
    final to = clampDouble(
      place.left - (view - place.width) / 2,
      0,
      position.maxScrollExtent,
    );
    if (MediaQuery.disableAnimationsOf(context)) return _scroll.jumpTo(to);
    unawaited(
      _scroll.animateTo(to, duration: _glide, curve: Curves.easeOutCubic),
    );
  });

  double _place(double room) {
    final widths = railWidths([
      for (final it in widget.items) (wanted: it.wanted, least: it.least),
    ], room - PlaceRail.gap * max(0, widget.items.length - 1));
    final before = {for (final it in _items) it.key: it};
    final places = <Object, ({double left, double width})>{};
    var left = 0.0;
    for (final (index, item) in widget.items.indexed) {
      places[item.key] = (left: left, width: widths[index]);
      left += widths[index] + PlaceRail.gap;
      _leaving.remove(item.key);
    }
    for (final MapEntry(:key, :value) in before.entries) {
      final stood = _places[key];
      if (places.containsKey(key) || stood == null) continue;
      _leaving[key] = (item: value, left: stood.left, width: stood.width);
    }
    _places = places;
    _items = widget.items;
    return max(0, left - PlaceRail.gap);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final all = constraints.maxWidth;
      final end = widget.end;
      final endWidth = end == null
          ? 0.0
          : clampDouble(end.wanted, 0, max(end.least, all));
      final room = max(0.0, all - (end == null ? 0 : endWidth + PlaceRail.gap));
      final width = _place(room);
      // Only what a person does glides. A window that changes takes all along.
      final still = _all != all || MediaQuery.disableAnimationsOf(context);
      _all = all;
      final arrives = _started;
      _started = true;
      final rail = SingleChildScrollView(
        controller: _scroll,
        scrollDirection: Axis.horizontal,
        physics: width <= room ? const NeverScrollableScrollPhysics() : null,
        child: FocusTraversalGroup(
          policy: ReadingOrderTraversalPolicy(
            requestFocusCallback: FollowsFocus.onlyFocus,
          ),
          child: SizedBox(
            key: _row,
            width: max(width, room),
            height: widget.height,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                for (final gone in _leaving.values.toList())
                  Positioned(
                    key: ValueKey(("leaving", gone.item.key)),
                    left: gone.left,
                    width: gone.width,
                    top: 0,
                    bottom: 0,
                    child: ExcludeInteraction(
                      excluding: true,
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(begin: 1, end: 0),
                        duration: still ? Duration.zero : _leave,
                        onEnd: () {
                          if (!mounted) return;
                          setState(() => _leaving.remove(gone.item.key));
                        },
                        builder: (context, there, child) => Opacity(
                          opacity: there,
                          child: Transform.scale(
                            scale: 0.92 + 0.08 * there,
                            child: child,
                          ),
                        ),
                        child: gone.item.child,
                      ),
                    ),
                  ),
                for (final item in _items)
                  AnimatedPositioned(
                    key: ValueKey(item.key),
                    duration: still ? Duration.zero : _glide,
                    curve: Curves.easeOutCubic,
                    left: _places[item.key]!.left,
                    width: _places[item.key]!.width,
                    top: 0,
                    bottom: 0,
                    child: _Comes(moves: arrives && !still, child: item.child),
                  ),
              ],
            ),
          ),
        ),
      );
      final row = SizedBox(
        width: room,
        height: widget.height,
        child: width <= room
            ? rail
            : FadingEdges(axis: Axis.horizontal, child: rail),
      );
      if (end == null) return row;
      return SizedBox(
        height: widget.height,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            row,
            AnimatedPositioned(
              key: ValueKey(end.key),
              duration: still ? Duration.zero : _glide,
              curve: Curves.easeOutCubic,
              left: widget.items.isEmpty ? 0 : min(width, room) + PlaceRail.gap,
              width: endWidth,
              top: 0,
              bottom: 0,
              child: end.child,
            ),
          ],
        ),
      );
    },
  );
}

/// Fades [child] in with a light spring, unless it was there from the start.
class _Comes extends HookWidget {
  const _Comes({required this.moves, required this.child});

  final bool moves;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final from = useMemoized(() => moves ? 0.0 : 1.0);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: from, end: 1),
      duration: const Duration(milliseconds: 320),
      builder: (context, there, child) => Opacity(
        opacity: Curves.easeOut.transform(min(1, there * 2)),
        child: Transform.scale(
          scale: 0.8 + 0.2 * Curves.easeOutBack.transform(there),
          child: child,
        ),
      ),
      child: child,
    );
  }
}

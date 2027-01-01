import "package:typewriter_panel/typewriter_panel.dart";

/// One thing on a [PlaceRail], [width] wide.
@immutable
class RailItem {
  const RailItem({required this.key, required this.width, required this.child});

  /// What it is. It glides along when it gets another place on the rail.
  final Object key;
  final double width;
  final Widget child;
}

/// A row whose items glide to their places. One that comes fades in where it
/// will stand, and one that goes fades out while the others close up. What does
/// not fit scrolls with the wheel, a trackpad, a finger or the right mouse
/// button, and [current] comes into view by itself. [end] follows the last item
/// and stays in view while they are scrolled.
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

  /// So much of the neighbour of [PlaceRail.current] shows beside it.
  static const _beside = 40.0;

  /// A wheel turns in steps from this size on. A trackpad moves in small ones.
  static const _step = 40.0;

  final _scroll = ScrollController();
  final _row = GlobalKey();

  /// Where each item stands, from the left.
  var _places = <Object, ({double left, double width})>{};
  var _items = <RailItem>[];

  /// Those that fade out, with where they stood.
  final _leaving = <Object, ({RailItem item, double left, double width})>{};
  final _keys = <Object, GlobalKey>{};
  double? _all;
  bool _started = false;

  /// Where the wheel sends the rail, while it is on its way.
  double? _goal;
  Drag? _drag;

  BuildContext? contextOf(Object key) => _keys[key]?.currentContext;

  /// Where the item of [key] stands on the screen, or null while it is
  /// scrolled out of view.
  Rect? rectOf(Object key) {
    final place = _places[key];
    final box = _row.currentContext?.findRenderObject();
    if (place == null || box is! RenderBox || !_scroll.hasClients) return null;
    final from = _scroll.offset;
    final middle = place.left + place.width / 2;
    if (middle < from || middle > from + _scroll.position.viewportDimension) {
      return null;
    }
    return box.localToGlobal(Offset(place.left, 0)) &
        Size(place.width, widget.height);
  }

  /// The current item and where it stood when it last came into view.
  (Object?, double?)? _shown;

  void _showCurrent({required bool glides}) =>
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final place = _places[widget.current];
        if (!mounted || place == null || !_scroll.hasClients) return;
        final position = _scroll.position;
        final first = place.left + place.width + _beside;
        final last = place.left - _beside;
        final view = position.viewportDimension;
        final to = clampDouble(
          first - view > last
              ? last
              : clampDouble(position.pixels, first - view, last),
          0,
          position.maxScrollExtent,
        );
        if (to == position.pixels) return;
        if (!glides || MediaQuery.disableAnimationsOf(context)) {
          return _scroll.jumpTo(to);
        }
        unawaited(
          _scroll.animateTo(to, duration: _glide, curve: Curves.easeOutCubic),
        );
      });

  /// Turns the wheel of a mouse, which only goes up and down, into the way the
  /// rail goes.
  void _onSignal(PointerSignalEvent signal) {
    if (signal is! PointerScrollEvent ||
        !_scroll.hasClients ||
        _scroll.position.maxScrollExtent == 0 ||
        signal.scrollDelta.dx.abs() > signal.scrollDelta.dy.abs()) {
      return;
    }
    GestureBinding.instance.pointerSignalResolver.register(signal, (_) {
      final by = signal.scrollDelta.dy;
      final position = _scroll.position;
      if (by.abs() < _step || MediaQuery.disableAnimationsOf(context)) {
        _goal = null;
        return position.pointerScroll(by);
      }
      final goal = _goal = clampDouble(
        (_goal ?? position.pixels) + by,
        0,
        position.maxScrollExtent,
      );
      unawaited(
        _scroll
            .animateTo(
              goal,
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
            )
            .whenComplete(() {
              if (_goal == goal) _goal = null;
            }),
      );
    });
  }

  double _place({required bool still}) {
    final before = {for (final it in _items) it.key: it};
    final places = <Object, ({double left, double width})>{};
    var left = 0.0;
    for (final item in widget.items) {
      places[item.key] = (left: left, width: item.width);
      left += item.width + PlaceRail.gap;
      _leaving.remove(item.key);
    }
    for (final MapEntry(:key, :value) in before.entries) {
      final stood = _places[key];
      if (places.containsKey(key) || stood == null) continue;
      _keys.remove(key);
      if (still) continue;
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

  /// The left button takes a place along, so the right one moves the rail.
  Widget _draggable({required Widget child}) => RawGestureDetector(
    gestures: {
      HorizontalDragGestureRecognizer:
          GestureRecognizerFactoryWithHandlers<HorizontalDragGestureRecognizer>(
            () => HorizontalDragGestureRecognizer(
              debugOwner: this,
              supportedDevices: const {PointerDeviceKind.mouse},
              allowedButtonsFilter: (buttons) => buttons == kSecondaryButton,
            ),
            (recognizer) => recognizer
              ..onStart = (start) {
                if (!_scroll.hasClients) return;
                _drag = _scroll.position.drag(start, () => _drag = null);
              }
              ..onUpdate = ((moved) => _drag?.update(moved))
              ..onEnd = ((end) => _drag?.end(end))
              ..onCancel = () => _drag?.cancel(),
          ),
    },
    child: Listener(onPointerSignal: _onSignal, child: child),
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final all = constraints.maxWidth;
      final end = widget.end;
      final endWidth = min(end?.width ?? 0, all);
      final room = max(0.0, all - (end == null ? 0 : endWidth + PlaceRail.gap));
      // Only what a person does glides. A window that changes takes all along.
      final still = _all != all || MediaQuery.disableAnimationsOf(context);
      final width = _place(still: still);
      final shown = (widget.current, _places[widget.current]?.left);
      if (_all != all || _shown != shown) _showCurrent(glides: _all == all);
      _shown = shown;
      _all = all;
      final arrives = _started;
      _started = true;
      final row = SizedBox(
        width: room,
        height: widget.height,
        child: FadingEdges(
          axis: Axis.horizontal,
          child: _draggable(
            child: SingleChildScrollView(
              controller: _scroll,
              scrollDirection: Axis.horizontal,
              physics: width <= room
                  ? const NeverScrollableScrollPhysics()
                  : null,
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
                              duration: _leave,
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
                          child: _Comes(
                            moves: arrives && !still,
                            child: KeyedSubtree(
                              key: _keys.putIfAbsent(item.key, GlobalKey.new),
                              child: item.child,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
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

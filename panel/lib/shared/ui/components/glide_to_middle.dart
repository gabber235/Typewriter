import "package:flutter/physics.dart";
import "package:typewriter_panel/typewriter_panel.dart";

/// Glides what is at [context] to the middle of what a person sees of the list
/// around it, as far as that list goes.
///
/// A sticky heading and a [FloatsOver] take room away, so nothing ends below
/// them. What is in a heading that never leaves the start of the list moves
/// nothing there. A list around that list only moves when it has to. Another
/// call on the way turns the glide to the new place without losing its speed.
///
/// Nothing in the panel has to call this for the focus: [FollowsFocus] does.
/// Call it for a mark that moves while the keyboard is somewhere else, such as
/// in a menu below a field.
///
/// What only just opened goes there [atOnce], since nobody saw it elsewhere.
void glideToMiddle(BuildContext context, {bool atOnce = false}) {
  final thing = context.findRenderObject();
  if (thing == null || !thing.attached) return;
  final still = atOnce || MediaQuery.disableAnimationsOf(context);
  final route = ModalRoute.of(context);
  final centered = <Axis>{};
  // How far the lists inside move it, which the ones around do not see yet.
  var moves = Offset.zero;
  var inside = thing;
  var list = Scrollable.maybeOf(context);
  while (list != null) {
    final position = list.position;
    final viewport = RenderAbstractViewport.maybeOf(inside);
    final box = list.context.findRenderObject();
    if (viewport == null || box is! RenderBox) return;
    if (position.maxScrollExtent > position.minScrollExtent &&
        !_standsStill(thing, viewport)) {
      final vertical = position.axis == Axis.vertical;
      final taken = _RoomTaken.of(thing, box, position.axis, route);
      final backwards = axisDirectionIsReversed(position.axisDirection);
      final moved = vertical ? moves.dy : moves.dx;
      double at(double alignment) =>
          viewport.getOffsetToReveal(thing, alignment).offset -
          (backwards ? -moved : moved);
      final atStart = at(0) - (backwards ? taken.after : taken.before);
      final atEnd = at(1) + (backwards ? taken.before : taken.after);
      final to = switch (atEnd <= atStart) {
        // It does not fit, so a person sees where it begins.
        false => atStart,
        true when centered.add(position.axis) => (atStart + atEnd) / 2,
        true => clampDouble(position.pixels, atEnd, atStart),
      };
      final goal = clampDouble(
        to,
        position.minScrollExtent,
        position.maxScrollExtent,
      );
      final change = (goal - position.pixels) * (backwards ? -1 : 1);
      moves += vertical ? Offset(0, change) : Offset(change, 0);
      _glide(position, goal, still: still);
    }
    inside = box;
    list = Scrollable.maybeOf(list.context);
  }
}

/// Whether [thing] is in one of the pinned headings that [viewport] starts with,
/// which stay where they are however far the list goes.
bool _standsStill(RenderObject thing, RenderAbstractViewport viewport) {
  if (viewport is! RenderViewportBase) return false;
  RenderObject? part = thing;
  while (part != null && part.parent != viewport) {
    part = part.parent;
  }
  var heading = viewport.firstChild;
  while (heading != null) {
    final geometry = heading.geometry;
    if (geometry == null ||
        geometry.maxScrollObstructionExtent < geometry.scrollExtent) {
      return false;
    }
    if (heading == part) return true;
    heading = viewport.childAfter(heading);
  }
  return false;
}

/// Glides to the middle when [marked] becomes true through a key.
///
/// It stays still when the mouse marks something, since a list may not move
/// away under the pointer.
void useGlideWhenMarked({required bool marked}) {
  final context = useContext();
  useEffect(() {
    if (!marked || !LeadingInput.isKeyboard) return null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (context.mounted) glideToMiddle(context);
    });
    return null;
  }, [marked]);
}

/// Keeps what has the keyboard in the middle of every list in the panel.
///
/// The panel has one around everything, so no list has to think of it. Only a
/// focus that moves by key counts.
class FollowsFocus extends StatefulWidget {
  const FollowsFocus({required this.child, super.key});

  final Widget child;

  /// Gives [node] the keyboard and leaves the scrolling to this. A traversal
  /// policy without it jumps there before anything can glide.
  static void onlyFocus(
    FocusNode node, {
    ScrollPositionAlignmentPolicy? alignmentPolicy,
    double? alignment,
    Duration? duration,
    Curve? curve,
  }) => node.requestFocus();

  @override
  State<FollowsFocus> createState() => _FollowsFocusState();
}

class _FollowsFocusState extends State<FollowsFocus> {
  late final LeadingInput _input;
  bool _waits = false;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_focusMoved);
    _input = LeadingInput.watch();
  }

  @override
  void dispose() {
    _input.dispose();
    FocusManager.instance.removeListener(_focusMoved);
    super.dispose();
  }

  void _focusMoved() {
    if (!LeadingInput.isKeyboard || _waits) return;
    _waits = true;
    // What was just built has a place after the frame. Several moves in one
    // frame end at the last.
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        _waits = false;
        final now = FocusManager.instance.primaryFocus;
        final context = now?.context;
        if (now is FocusScopeNode || context == null || !context.mounted) {
          return;
        }
        glideToMiddle(context);
      })
      ..ensureVisualUpdate();
  }

  @override
  Widget build(BuildContext context) => FocusTraversalGroup(
    policy: ReadingOrderTraversalPolicy(
      requestFocusCallback: FollowsFocus.onlyFocus,
    ),
    child: widget.child,
  );
}

/// Tells the lists below [child] that it floats over them, such as the main
/// button of a page, so that nothing with the keyboard ends under it.
class FloatsOver extends StatefulWidget {
  const FloatsOver({required this.child, super.key});

  final Widget child;

  static final _all = <_FloatsOverState>{};

  /// What floats over [box] now, each where it is in [box]. Ask for it once
  /// everything has its place.
  static List<Rect> placesOver(BuildContext context, RenderBox box) {
    final route = ModalRoute.of(context);
    final shown = _placeOf(box);
    return [
      for (final floating in _all)
        if (floating.placeIn(route) case final place?
            when place.overlaps(shown))
          MatrixUtils.transformRect(box.getTransformTo(null)..invert(), place),
    ];
  }

  @override
  State<FloatsOver> createState() => _FloatsOverState();
}

class _FloatsOverState extends State<FloatsOver> {
  @override
  void initState() {
    super.initState();
    FloatsOver._all.add(this);
  }

  @override
  void dispose() {
    FloatsOver._all.remove(this);
    super.dispose();
  }

  Rect? placeIn(ModalRoute<Object?>? route) {
    if (ModalRoute.of(context) != route) return null;
    return switch (context.findRenderObject()) {
      final RenderBox box when box.attached && box.hasSize => _placeOf(box),
      _ => null,
    };
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

Rect _placeOf(RenderObject thing) =>
    MatrixUtils.transformRect(thing.getTransformTo(null), thing.semanticBounds);

/// How much of the start and the end of a list lies below something else, with
/// a little air.
class _RoomTaken {
  const _RoomTaken(this.before, this.after);

  /// Only what floats over the lane of [thing] is in its way.
  factory _RoomTaken.of(
    RenderObject thing,
    RenderBox list,
    Axis axis,
    ModalRoute<Object?>? route,
  ) {
    final vertical = axis == Axis.vertical;
    final (here, shown) = (_placeOf(thing), _placeOf(list));
    var (before, after) = (0.0, 0.0);
    for (final floating in FloatsOver._all) {
      final place = floating.placeIn(route);
      if (place == null || !place.overlaps(shown)) continue;
      final inLane = vertical
          ? place.left < here.right && place.right > here.left
          : place.top < here.bottom && place.bottom > here.top;
      if (!inLane) continue;
      final (top, bottom) = vertical
          ? (place.top - shown.top, shown.bottom - place.bottom)
          : (place.left - shown.left, shown.right - place.right);
      final along = vertical ? place.height : place.width;
      if (top < bottom) {
        before = max(before, top + along + _air);
      } else {
        after = max(after, bottom + along + _air);
      }
    }
    return _RoomTaken(before, after);
  }

  static const _air = 8.0;

  final double before;
  final double after;
}

final _glides = Expando<_Glide>();

void _glide(ScrollPosition position, double to, {required bool still}) {
  final before = _glides[position];
  final runs = before != null && before.runs;
  if (still || position is! ScrollActivityDelegate) {
    if (runs || position.pixels != to) position.jumpTo(to);
    return;
  }
  if (runs) return before.way.turnTo(to);
  if ((position.pixels - to).abs() < 0.5) return;
  position.beginActivity(
    _glides[position] = _Glide(
      position as ScrollActivityDelegate,
      _Way(position.pixels, to),
      vsync: position.context.vsync,
    ),
  );
}

/// Drives a list along [way].
class _Glide extends DrivenScrollActivity {
  _Glide(ScrollActivityDelegate delegate, this.way, {required super.vsync})
    : super.simulation(delegate, way);

  final _Way way;
  bool runs = true;

  // The list can be used on its way.
  @override
  bool get shouldIgnorePointer => false;

  @override
  void dispose() {
    runs = false;
    super.dispose();
  }
}

/// The way to a place, like that of something on a spring that never swings
/// past it.
///
/// It can turn to another place and keeps its speed. A new animation would
/// stand still in its first frame, which is every other frame while somebody
/// holds a key.
class _Way extends Simulation {
  _Way(double from, double to) : _spring = _to(from, to, 0);

  SpringSimulation _spring;
  double _since = 0;
  double _now = 0;

  /// Most of the way takes a fifth of a second.
  static SpringSimulation _to(double from, double to, double speed) =>
      SpringSimulation(
        SpringDescription.withDampingRatio(mass: 1, stiffness: 380),
        from,
        to,
        speed,
        snapToEnd: true,
        tolerance: const Tolerance(distance: 0.3, velocity: 8),
      );

  void turnTo(double to) {
    final passed = _now - _since;
    _spring = _to(_spring.x(passed), to, _spring.dx(passed));
    _since = _now;
  }

  @override
  double x(double time) => _spring.x((_now = time) - _since);

  @override
  double dx(double time) => _spring.dx(time - _since);

  @override
  bool isDone(double time) => _spring.isDone(time - _since);
}

import "package:typewriter_panel/typewriter_panel.dart";

/// Names a person reads to choose where to let something go. A [HeldAside] goes
/// beside them for as long as the pointer is over them.
class ReadWhileHolding extends StatelessWidget {
  const ReadWhileHolding({
    required this.child,
    this.active = true,
    this.whole = false,
    this.says,
    super.key,
  });

  /// Whether what is held can land here.
  final bool active;

  /// Whether this is a list, where a person reads the others too. What is held
  /// goes beside all of it when there is room, and beside the one name under
  /// the pointer otherwise.
  final bool whole;

  /// What letting go here does. It shows with what is held, so that it does not
  /// cover a name.
  final String? says;
  final Widget child;

  @override
  Widget build(BuildContext context) => MetaData(
    behavior: HitTestBehavior.translucent,
    metaData: active ? this : null,
    child: child,
  );

  /// The names under the pointer, from the ones that matter most.
  static List<_Names> _at(Offset pointer, int view) {
    final under = HitTestResult();
    WidgetsBinding.instance.hitTestInView(under, pointer, view);
    final names = [
      for (final box
          in under.path.map((it) => it.target).whereType<RenderMetaData>())
        if (box.metaData case final ReadWhileHolding names)
          (
            box: box,
            place: MatrixUtils.transformRect(
              box.getTransformTo(null),
              Offset.zero & box.size,
            ),
            whole: names.whole,
            says: names.says,
          ),
    ];
    return [
      ...names.where((it) => it.whole),
      ...names.whereNot((it) => it.whole),
    ];
  }
}

typedef _Names = ({RenderBox box, Rect place, bool whole, String? says});

/// How much room what a drop does takes above or below what is held.
const _noteRoom = 36.0;

/// The shortest way for [held] to leave [names] free, or null when it does not
/// fit beside them within [room]. A way it went before, as [along], stays the
/// way.
Offset? wayAside(
  Rect held,
  Rect names, {
  required Rect room,
  AxisDirection? along,
}) {
  const gap = 8.0;
  final ways = {
    AxisDirection.right: Offset(names.right + gap - held.left, 0),
    AxisDirection.down: Offset(0, names.bottom + gap - held.top),
    AxisDirection.left: Offset(names.left - gap - held.right, 0),
    AxisDirection.up: Offset(0, names.top - gap - held.bottom),
  };
  bool fits(Offset by) {
    final there = held.shift(by);
    return by.dx != 0
        ? there.left >= room.left && there.right <= room.right
        : there.top >= room.top + _noteRoom &&
              there.bottom <= room.bottom - _noteRoom;
  }

  if (ways[along] case final by? when fits(by)) return by;
  return ways.values.where(fits).sortedBy((by) => by.distance).firstOrNull;
}

/// What a person holds while they drag it, at the pointer or beside the
/// [ReadWhileHolding] below that.
///
/// It keeps its size and its looks. It glides aside and back, and while it is
/// beside a list it follows the pointer along it.
class HeldAside extends StatefulWidget {
  const HeldAside({
    required this.at,
    required this.anchor,
    required this.child,
    this.returns = false,
    this.onAside,
    super.key,
  });

  /// Where the pointer is on the screen.
  final ValueListenable<Offset?> at;

  /// How far the pointer is from the corner of [child].
  final Offset anchor;

  /// Whether it belongs at the pointer, whatever is below that.
  final bool returns;

  /// Hears how far it is from where the hand has it.
  final ValueChanged<Offset>? onAside;
  final Widget child;

  @override
  State<HeldAside> createState() => _HeldAsideState();
}

class _HeldAsideState extends State<HeldAside>
    with SingleTickerProviderStateMixin {
  late final _glide = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
    value: 1,
  )..addListener(_show);
  final _aside = ValueNotifier(Offset.zero);
  final _says = ValueNotifier<String?>(null);

  /// Where the start of it is on the screen, without going aside and with.
  double _heldLeft = 0;
  final _left = ValueNotifier<double>(0);
  RenderBox? _beside;
  AxisDirection? _along;
  Offset _goal = Offset.zero;
  Offset _from = Offset.zero;

  @override
  void initState() {
    super.initState();
    widget.at.addListener(_look);
    WidgetsBinding.instance.addPostFrameCallback(_lookAgain);
  }

  @override
  void didUpdateWidget(HeldAside oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.at == widget.at) return;
    oldWidget.at.removeListener(_look);
    widget.at.addListener(_look);
  }

  @override
  void dispose() {
    widget.at.removeListener(_look);
    _glide.dispose();
    _aside.dispose();
    _says.dispose();
    _left.dispose();
    super.dispose();
  }

  /// The page below may open, scroll or grow while the pointer stays. This asks
  /// for no frames of its own.
  void _lookAgain(Duration _) {
    if (!mounted) return;
    _look();
    WidgetsBinding.instance.addPostFrameCallback(_lookAgain);
  }

  void _look() {
    final pointer = widget.at.value;
    final box = context.findRenderObject();
    if (pointer == null || box is! RenderBox || !box.hasSize) return;
    final held = (pointer - widget.anchor) & box.size;
    _heldLeft = held.left;
    final room = Offset.zero & MediaQuery.sizeOf(context);
    RenderBox? beside;
    Offset? goal;
    final below = widget.returns
        ? const <_Names>[]
        : ReadWhileHolding._at(pointer, View.of(context).viewId);
    for (final names in below) {
      goal = wayAside(
        held,
        names.place,
        room: room,
        along: identical(names.box, _beside) ? _along : null,
      );
      if (goal == null) continue;
      beside = names.box;
      break;
    }
    _says.value = below.map((it) => it.says).nonNulls.firstOrNull;
    _goal = goal ?? Offset.zero;
    final along = switch (goal) {
      null => null,
      Offset(:final dx) when dx != 0 =>
        dx > 0 ? AxisDirection.right : AxisDirection.left,
      Offset(:final dy) => dy > 0 ? AxisDirection.down : AxisDirection.up,
    };
    if (beside != _beside || along != _along) {
      _beside = beside;
      _along = along;
      _from = _aside.value - _goal;
      if (MediaQuery.disableAnimationsOf(context) || _from == Offset.zero) {
        _glide.value = 1;
      } else {
        unawaited(_glide.forward(from: 0));
      }
    }
    _show();
  }

  void _show() {
    final left = 1 - Curves.easeOutCubic.transform(_glide.value);
    _aside.value = _goal + _from * left;
    _left.value = _heldLeft + _aside.value.dx;
    widget.onAside?.call(_aside.value);
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: _aside,
    child: Stack(
      clipBehavior: Clip.none,
      children: [
        widget.child,
        Positioned.fill(
          child: ValueListenableBuilder(
            valueListenable: _says,
            builder: (context, says, _) =>
                _Note(says, above: _along == AxisDirection.up, left: _left),
          ),
        ),
      ],
    ),
    builder: (context, aside, child) =>
        Transform.translate(offset: aside, child: child),
  );
}

/// What letting go does, on the side of what is held that is away from the
/// names.
class _Note extends StatelessWidget {
  const _Note(this.says, {required this.above, required this.left});

  final String? says;
  final bool above;
  final ValueListenable<double> left;

  @override
  Widget build(BuildContext context) => CustomSingleChildLayout(
    delegate: _NotePlace(
      above: above,
      left: left,
      screen: MediaQuery.sizeOf(context).width,
    ),
    child: AnimatedSwitcher(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 140),
      layoutBuilder: (current, before) => Stack(
        alignment: AlignmentDirectional.topStart,
        children: [...before, ?current],
      ),
      child: switch (says) {
        null => const SizedBox.shrink(),
        final says => DropHintChip(key: ValueKey(says), hint: says),
      },
    ),
  );
}

/// Says what releasing what is held here would do.
class DropHintChip extends StatelessWidget {
  const DropHintChip({required this.hint, super.key});

  final String hint;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.inverseSurface,
      borderRadius: context.shapes.smallBorderRadius,
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: context.spacing.space2,
          vertical: context.spacing.space1,
        ),
        child: Text(
          hint,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.labelSmall
              ?.copyWith(color: scheme.onInverseSurface),
        ),
      ),
    );
  }
}

class _NotePlace extends SingleChildLayoutDelegate {
  _NotePlace({required this.above, required this.left, required this.screen})
    : super(relayout: left);

  static const _gap = 6.0;

  /// How far it stays from the edges of the screen.
  static const _edge = 8.0;

  final bool above;

  /// Where what is held starts on the [screen], which is this wide.
  final ValueListenable<double> left;
  final double screen;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints(maxWidth: max(0, min(280, screen - _edge * 2)));

  @override
  Offset getPositionForChild(Size size, Size childSize) => Offset(
    max(_edge, min(left.value, screen - _edge - childSize.width)) - left.value,
    above ? -childSize.height - _gap : size.height + _gap,
  );

  @override
  bool shouldRelayout(_NotePlace oldDelegate) =>
      above != oldDelegate.above ||
      left != oldDelegate.left ||
      screen != oldDelegate.screen;
}

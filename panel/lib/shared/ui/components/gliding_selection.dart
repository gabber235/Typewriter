import "package:typewriter_panel/typewriter_panel.dart";

/// Draws one highlight behind whichever [SelectionMark] in [child] is on. When
/// another one takes over, the highlight glides there instead of blinking from
/// one row to the next.
class GlidingSelection extends StatefulWidget {
  const GlidingSelection({required this.child, this.ring, super.key});

  final Widget child;

  /// Draws the focus ring on the highlight, so it glides along, for a list that
  /// has the keyboard as a whole. Null leaves the ring to the rows.
  final Color? ring;

  /// The highlight on what [context] stands on.
  static Color colorOf(BuildContext context) {
    final color = context.isDarkMode
        ? context.colors.surfaceRaised
        : context.colors.surface;
    // On a card of the same color it would not show.
    return Surface.colorOf(context) == color
        ? Color.alphaBlend(
            context.colors.contentPrimary.withValues(alpha: 0.08),
            color,
          )
        : color;
  }

  @override
  State<GlidingSelection> createState() => _GlidingSelectionState();
}

class _GlidingSelectionState extends State<GlidingSelection>
    with SingleTickerProviderStateMixin {
  late final AnimationController _glide;

  /// Counts up when a list in it scrolls, which moves the mark without
  /// painting anything around that list again.
  final _scrolled = ValueNotifier(0);
  bool _still = false;
  _RenderSelectionMark? _mark;

  /// Where the highlight was painted last. A mark that leaves can no longer
  /// tell where it stood.
  Rect? _painted;

  /// Where the highlight was when the current mark took over, or null when it
  /// was nowhere.
  Rect? _from;

  @override
  void initState() {
    super.initState();
    _glide = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 380),
      value: 1,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.disableAnimationsOf(context);
  }

  void _show(_RenderSelectionMark mark) {
    if (_mark == mark) return;
    if (_mark != null) _from = _painted;
    _mark = mark;
    _from == null || _still ? _glide.value = 1 : _glide.forward(from: 0);
  }

  void _hide(_RenderSelectionMark mark) {
    if (_mark != mark) return;
    // The next mark may only come later in this same frame.
    _from = _painted;
    _mark = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _mark == null) _from = _painted = null;
    });
  }

  Rect? _rect() => _painted = _place();

  Rect? _place() {
    final own = context.findRenderObject();
    final mark = _mark;
    if (mark == null || own is! RenderBox) return null;
    if (!mark.attached || !mark.hasSize || !own.attached) return null;
    final to = MatrixUtils.transformRect(
      mark.getTransformTo(own),
      Offset.zero & mark.size,
    );
    final from = _from;
    if (from == null || _glide.isCompleted) return to;
    // The side that leads gets there first, so the highlight stretches on the
    // way and settles into its new place.
    final leads = Curves.easeOutQuint.transform(_glide.value);
    final trails = Curves.easeInOutCubic.transform(_glide.value);
    final down = to.top > from.top;
    double at(double from, double to, double progress) =>
        lerpDouble(from, to, progress)!;
    return Rect.fromLTRB(
      at(from.left, to.left, leads),
      at(from.top, to.top, down ? trails : leads),
      at(from.right, to.right, leads),
      at(from.bottom, to.bottom, down ? leads : trails),
    );
  }

  @override
  void dispose() {
    _glide.dispose();
    _scrolled.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _HighlightPainter(
      rect: _rect,
      glide: _glide,
      scrolled: _scrolled,
      color: GlidingSelection.colorOf(context),
      radius: context.shapes.medium,
      ring: widget.ring,
    ),
    child: NotificationListener<ScrollUpdateNotification>(
      onNotification: (_) {
        _scrolled.value++;
        return false;
      },
      child: _SelectionScope(state: this, child: widget.child),
    ),
  );
}

class _SelectionScope extends InheritedWidget {
  const _SelectionScope({required this.state, required super.child});

  final _GlidingSelectionState state;

  @override
  bool updateShouldNotify(_SelectionScope oldWidget) =>
      state != oldWidget.state;
}

class _HighlightPainter extends CustomPainter {
  _HighlightPainter({
    required this.rect,
    required this.glide,
    required Listenable scrolled,
    required this.color,
    required this.radius,
    required this.ring,
  }) : super(repaint: Listenable.merge([glide, scrolled]));

  final Rect? Function() rect;
  final Animation<double> glide;
  final Color color;
  final double radius;
  final Color? ring;

  static const _ringWidth = 2.0;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = this.rect();
    if (rect == null) return;
    final shape = RRect.fromRectAndRadius(rect, Radius.circular(radius));
    canvas
      ..save()
      // A mark that scrolled out of its list takes the highlight with it.
      ..clipRect(Offset.zero & size)
      ..drawRRect(shape, Paint()..color = color);
    if (ring case final ring?) {
      canvas.drawRRect(
        shape.deflate(_ringWidth / 2),
        Paint()
          ..color = ring
          ..style = PaintingStyle.stroke
          ..strokeWidth = _ringWidth,
      );
    }
    canvas.restore();
  }

  // The mark may stand somewhere else.
  @override
  bool shouldRepaint(_HighlightPainter old) => true;
}

/// A place the highlight of the [GlidingSelection] around it goes to while it
/// is [on].
class SelectionMark extends SingleChildRenderObjectWidget {
  const SelectionMark({
    required this.on,
    required Widget super.child,
    super.key,
  });

  final bool on;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderSelectionMark(_stateOf(context), on: on);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderSelectionMark)
        ..follow(_stateOf(context))
        ..select(on: on);

  static _GlidingSelectionState? _stateOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_SelectionScope>()?.state;
}

class _RenderSelectionMark extends RenderProxyBox {
  _RenderSelectionMark(this._selection, {required this._on});

  _GlidingSelectionState? _selection;
  void follow(_GlidingSelectionState? value) {
    if (_selection == value) return;
    if (_on) _selection?._hide(this);
    _selection = value;
    if (_on && attached) value?._show(this);
  }

  bool _on;
  void select({required bool on}) {
    if (_on == on) return;
    _on = on;
    if (attached) on ? _selection?._show(this) : _selection?._hide(this);
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    if (_on) _selection?._show(this);
  }

  @override
  void detach() {
    if (_on) _selection?._hide(this);
    super.detach();
  }
}

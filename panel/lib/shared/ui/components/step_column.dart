import "package:typewriter_panel/typewriter_panel.dart";

/// Things below each other, with [gap] between them, each as wide as there is
/// room unless it need not [stretch].
/// One that shows nothing now keeps no gap either, so what is there stays as far
/// apart as it should.
///
/// Things that happen one after another are [joined]: a line goes from each to
/// the next, below where their words begin.
class StepColumn extends MultiChildRenderObjectWidget {
  const StepColumn({
    required super.children,
    this.gap = 0,
    this.joined = false,
    this.stretch = true,
    super.key,
  });

  final double gap;
  final bool joined;
  final bool stretch;

  Color? _lineOf(BuildContext context) =>
      joined ? context.colors.borderSubtle : null;

  @override
  RenderStepColumn createRenderObject(BuildContext context) => RenderStepColumn(
    gap: gap,
    line: _lineOf(context),
    stretch: stretch,
    direction: Directionality.of(context),
  );

  @override
  void updateRenderObject(
    BuildContext context,
    RenderStepColumn renderObject,
  ) => renderObject
    ..gap = gap
    ..line = _lineOf(context)
    ..stretch = stretch
    ..direction = Directionality.of(context);
}

class _StepParentData extends ContainerBoxParentData<RenderBox> {}

class RenderStepColumn extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _StepParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _StepParentData> {
  RenderStepColumn({
    required this._gap,
    required this._line,
    required this._stretch,
    required this._direction,
  });

  /// How far the line stands from where the steps begin.
  static const _inset = 24.0;
  static const _thickness = 3.0;

  double _gap;
  double get gap => _gap;
  set gap(double value) {
    if (value == _gap) return;
    _gap = value;
    markNeedsLayout();
  }

  /// What the line between two steps is drawn with, or null without one.
  Color? get line => _line;
  Color? _line;
  set line(Color? value) {
    if (value == _line) return;
    _line = value;
    markNeedsPaint();
  }

  bool _stretch;
  bool get stretch => _stretch;
  set stretch(bool value) {
    if (value == _stretch) return;
    _stretch = value;
    markNeedsLayout();
  }

  TextDirection _direction;
  TextDirection get direction => _direction;
  set direction(TextDirection value) {
    if (value == _direction) return;
    _direction = value;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _StepParentData) {
      child.parentData = _StepParentData();
    }
  }

  Iterable<RenderBox> get _children sync* {
    for (var child = firstChild; child != null; child = childAfter(child)) {
      yield child;
    }
  }

  double _stacked(double Function(RenderBox child) heightOf) {
    var total = 0.0;
    for (final child in _children) {
      final height = heightOf(child);
      if (height <= 0) continue;
      total += total > 0 ? _gap + height : height;
    }
    return total;
  }

  double _widest(double Function(RenderBox child) widthOf) =>
      _children.fold(0, (widest, child) => max(widest, widthOf(child)));

  @override
  double computeMinIntrinsicWidth(double height) =>
      _widest((child) => child.getMinIntrinsicWidth(double.infinity));

  @override
  double computeMaxIntrinsicWidth(double height) =>
      _widest((child) => child.getMaxIntrinsicWidth(double.infinity));

  @override
  double computeMinIntrinsicHeight(double width) =>
      _stacked((child) => child.getMinIntrinsicHeight(width));

  @override
  double computeMaxIntrinsicHeight(double width) =>
      _stacked((child) => child.getMaxIntrinsicHeight(width));

  bool _fills(BoxConstraints constraints) =>
      _stretch && constraints.hasBoundedWidth;

  BoxConstraints _forChild(BoxConstraints constraints) => BoxConstraints(
    minWidth: _fills(constraints) ? constraints.maxWidth : 0,
    maxWidth: constraints.maxWidth,
  );

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final each = _forChild(constraints);
    return constraints.constrain(
      Size(
        _fills(constraints)
            ? constraints.maxWidth
            : _widest((child) => child.getDryLayout(each).width),
        _stacked((child) => child.getDryLayout(each).height),
      ),
    );
  }

  @override
  void performLayout() {
    final each = _forChild(constraints);
    var down = 0.0;
    var widest = 0.0;
    for (final child in _children) {
      child.layout(each, parentUsesSize: true);
      widest = max(widest, child.size.width);
      final shows = child.size.height > 0;
      if (shows && down > 0) down += _gap;
      (child.parentData! as _StepParentData).offset = Offset(0, down);
      down += child.size.height;
    }
    size = constraints.constrain(
      Size(_fills(constraints) ? constraints.maxWidth : widest, down),
    );
    if (_stretch || _direction == TextDirection.ltr) return;
    for (final child in _children) {
      final at = child.parentData! as _StepParentData;
      at.offset = Offset(size.width - child.size.width, at.offset.dy);
    }
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_line case final line?) {
      final left = switch (_direction) {
        TextDirection.ltr => _inset,
        TextDirection.rtl => size.width - _inset - _thickness,
      };
      final paint = Paint()..color = line;
      double? from;
      for (final child in _children) {
        if (child.size.height <= 0) continue;
        final top = (child.parentData! as _StepParentData).offset.dy;
        if (from != null) {
          context.canvas.drawRect(
            Rect.fromLTRB(left, from, left + _thickness, top).shift(offset),
            paint,
          );
        }
        from = top + child.size.height;
      }
    }
    defaultPaint(context, offset);
  }

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) =>
      defaultComputeDistanceToFirstActualBaseline(baseline);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}

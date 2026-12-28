import "package:typewriter_panel/typewriter_panel.dart";

/// Small things in one line, of which the last ones fold into one when there is
/// no room for all, such as "+2".
///
/// [folded] makes what stands for that many of the last [children].
class FoldRow extends StatelessWidget {
  const FoldRow({
    required this.children,
    required this.folded,
    this.spacing = 4,
    super.key,
  });

  final List<Widget> children;
  final Widget Function(int count) folded;
  final double spacing;

  @override
  Widget build(BuildContext context) => _Fold(
    spacing: spacing,
    count: children.length,
    children: [
      ...children,
      for (var count = 1; count <= children.length; count++) folded(count),
    ],
  );
}

class _Fold extends MultiChildRenderObjectWidget {
  const _Fold({
    required this.spacing,
    required this.count,
    required super.children,
  });

  final double spacing;

  /// How many of the children are the real ones. As many stand for them.
  final int count;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderFold(spacing, count);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderFold)
        ..spacing = spacing
        ..count = count
        ..markNeedsLayout();
}

class _FoldPlace extends ContainerBoxParentData<RenderBox> {
  bool shown = false;
}

class _RenderFold extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _FoldPlace>,
        RenderBoxContainerDefaultsMixin<RenderBox, _FoldPlace> {
  _RenderFold(this.spacing, this.count);

  double spacing;
  int count;

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _FoldPlace) child.parentData = _FoldPlace();
  }

  /// Which ones show in [room], when each is as wide as in [widths].
  List<int> _shownIn(double room, List<double> widths) {
    double wide(List<int> shown) =>
        shown.map((index) => widths[index]).sum +
        spacing * max(0, shown.length - 1);
    for (var stays = count; stays > 0; stays--) {
      final shown = [
        for (var index = 0; index < stays; index++) index,
        if (stays < count) count + (count - stays) - 1,
      ];
      if (wide(shown) <= room + precisionErrorTolerance) return shown;
    }
    return count == 0 ? const [] : [2 * count - 1];
  }

  List<double> get _wishes => [
    for (final child in getChildrenAsList())
      child.getMaxIntrinsicWidth(double.infinity),
  ];

  double _widthIn(double room) {
    final widths = _wishes;
    final shown = _shownIn(room, widths);
    return shown.map((index) => widths[index]).sum +
        spacing * max(0, shown.length - 1);
  }

  @override
  double computeMaxIntrinsicWidth(double height) => _widthIn(double.infinity);

  /// The first one, and what stands for the others.
  @override
  double computeMinIntrinsicWidth(double height) {
    if (count == 0) return 0;
    final widths = _wishes;
    return widths.first +
        (count == 1 ? 0 : spacing + widths[count + (count - 1) - 1]);
  }

  @override
  double computeMinIntrinsicHeight(double width) => getChildrenAsList()
      .map((child) => child.getMinIntrinsicHeight(double.infinity))
      .fold(0, max);

  @override
  double computeMaxIntrinsicHeight(double width) =>
      computeMinIntrinsicHeight(width);

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.constrain(
    Size(
      _widthIn(constraints.maxWidth),
      getChildrenAsList()
          .map((child) => child.getDryLayout(const BoxConstraints()).height)
          .fold(0, max),
    ),
  );

  @override
  void performLayout() {
    final children = getChildrenAsList();
    for (final child in children) {
      child.layout(
        BoxConstraints(maxWidth: constraints.maxWidth),
        parentUsesSize: true,
      );
      (child.parentData! as _FoldPlace).shown = false;
    }
    final height = children.map((child) => child.size.height).fold(0.0, max);
    var at = 0.0;
    for (final index in _shownIn(constraints.maxWidth, [
      for (final child in children) child.size.width,
    ])) {
      final child = children[index];
      (child.parentData! as _FoldPlace)
        ..shown = true
        ..offset = Offset(at, (height - child.size.height) / 2);
      at += child.size.width + spacing;
    }
    size = constraints.constrain(Size(max(0, at - spacing), height));
  }

  Iterable<RenderBox> get _shown => getChildrenAsList().where(
    (child) => (child.parentData! as _FoldPlace).shown,
  );

  @override
  void paint(PaintingContext context, Offset offset) {
    for (final child in _shown) {
      context.paintChild(
        child,
        offset + (child.parentData! as _FoldPlace).offset,
      );
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      _shown.any(
        (child) => result.addWithPaintOffset(
          offset: (child.parentData! as _FoldPlace).offset,
          position: position,
          hitTest: (result, place) => child.hitTest(result, position: place),
        ),
      );

  // Somebody who cannot see it hears every name, and never a number.
  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) =>
      getChildrenAsList().take(count).forEach(visitor);
}

/// A [text] with [details] at the end of the line. The text gets its room
/// first, and the details what is left, but never less than they need.
class TextFirst extends MultiChildRenderObjectWidget {
  TextFirst({
    required Widget text,
    required Widget details,
    this.gap = 16,
    super.key,
  }) : super(children: [text, details]);

  final double gap;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderTextFirst(gap);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderTextFirst).gap = gap;
}

class _TextFirstPlace extends ContainerBoxParentData<RenderBox> {}

class _RenderTextFirst extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _TextFirstPlace>,
        RenderBoxContainerDefaultsMixin<RenderBox, _TextFirstPlace> {
  _RenderTextFirst(this._gap);

  double _gap;
  double get gap => _gap;
  set gap(double value) {
    if (_gap == value) return;
    _gap = value;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _TextFirstPlace) {
      child.parentData = _TextFirstPlace();
    }
  }

  (BoxConstraints, BoxConstraints) _shares(double width) {
    final (text, details) = (firstChild!, lastChild!);
    final wish = details.getMaxIntrinsicWidth(double.infinity);
    final least = min(details.getMinIntrinsicWidth(double.infinity), wish);
    final left = width - _gap - text.getMaxIntrinsicWidth(double.infinity);
    final given = clampDouble(left, least, wish);
    return (
      BoxConstraints(maxWidth: max(0, width - _gap - given)),
      BoxConstraints(maxWidth: min(given, width)),
    );
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final (text, details) = _shares(constraints.maxWidth);
    return constraints.constrain(
      Size(
        constraints.maxWidth,
        max(
          firstChild!.getDryLayout(text).height,
          lastChild!.getDryLayout(details).height,
        ),
      ),
    );
  }

  @override
  void performLayout() {
    final (text, details) = _shares(constraints.maxWidth);
    final (first, last) = (firstChild!, lastChild!);
    first.layout(text, parentUsesSize: true);
    last.layout(details, parentUsesSize: true);
    size = constraints.constrain(
      Size(constraints.maxWidth, max(first.size.height, last.size.height)),
    );
    (first.parentData! as _TextFirstPlace).offset = Offset(
      0,
      (size.height - first.size.height) / 2,
    );
    (last.parentData! as _TextFirstPlace).offset = Offset(
      size.width - last.size.width,
      (size.height - last.size.height) / 2,
    );
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}

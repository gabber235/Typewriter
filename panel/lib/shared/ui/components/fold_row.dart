import "package:typewriter_panel/typewriter_panel.dart";

/// Small things in one line, of which the last ones fold into one when there is
/// no room for all, such as "+2".
///
/// [folded] makes what stands for that many of the last [children], up to all
/// of them. A single one never folds, since that says less in as much room.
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

/// Actions in one line, of which the last ones fold into what [more] makes,
/// such as a menu with them. What is folded can neither be pressed nor reached
/// with the keyboard here.
///
/// It is as high as one of them, however little room there is, so what stands
/// below never moves.
class FoldActions extends HookWidget {
  const FoldActions({
    required this.children,
    required this.more,
    this.alwaysMore = false,
    this.spacing = 4,
    super.key,
  });

  final List<Widget> children;

  /// What stands for that many of the last [children]. With [alwaysMore] it
  /// holds others as well, so it also stands beside all of them, for none.
  final Widget Function(int count) more;
  final bool alwaysMore;
  final double spacing;

  @override
  Widget build(BuildContext context) {
    final count = children.length;
    final shows = useState(count);
    return _Fold(
      spacing: spacing,
      count: count,
      alwaysFolds: alwaysMore,
      onShown: (stays) {
        if (context.mounted) shows.value = stays;
      },
      children: [
        for (final (index, child) in children.indexed)
          ExcludeInteraction(excluding: index >= shows.value, child: child),
        for (var folded = alwaysMore ? 0 : 1; folded <= count; folded++)
          ExcludeInteraction(
            excluding: folded != count - shows.value,
            child: more(folded),
          ),
      ],
    );
  }
}

/// Small things in lines as a [Wrap] has them, of which the last ones fold into
/// one when a bounded height has no line for them.
class FoldWrap extends StatelessWidget {
  const FoldWrap({
    required this.children,
    required this.folded,
    this.spacing = 4,
    this.lineSpacing = 4,
    super.key,
  });

  final List<Widget> children;

  /// What stands for that many of the last [children].
  final Widget Function(int count) folded;
  final double spacing;
  final double lineSpacing;

  @override
  Widget build(BuildContext context) => _Fold(
    spacing: spacing,
    lineSpacing: lineSpacing,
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
    this.lineSpacing,
    this.alwaysFolds = false,
    this.onShown,
  });

  final double spacing;

  /// The room between two lines, or null when there is only one.
  final double? lineSpacing;

  /// How many of the children are the real ones. As many stand for them.
  final int count;

  /// Whether something stands for the rest also when all of them show. It is
  /// the first of what stands for them then.
  final bool alwaysFolds;

  /// Is told how many show, after the frame in which that changed. Nobody can
  /// use the others then, with a screen reader either.
  final ValueChanged<int>? onShown;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderFold(spacing, lineSpacing, count, alwaysFolds, onShown);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderFold)
        ..spacing = spacing
        ..lineSpacing = lineSpacing
        ..count = count
        ..alwaysFolds = alwaysFolds
        ..onShown = onShown
        ..markNeedsLayout();
}

class _FoldPlace extends ContainerBoxParentData<RenderBox> {
  bool shown = false;
}

class _RenderFold extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _FoldPlace>,
        RenderBoxContainerDefaultsMixin<RenderBox, _FoldPlace> {
  _RenderFold(
    this.spacing,
    this.lineSpacing,
    this.count,
    this.alwaysFolds,
    this.onShown,
  );

  double spacing;
  double? lineSpacing;
  int count;
  bool alwaysFolds;
  ValueChanged<int>? onShown;
  int? _told;

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _FoldPlace) child.parentData = _FoldPlace();
  }

  /// Which child stands for that many of the last ones.
  int _foldOf(int folded) => count + folded - (alwaysFolds ? 0 : 1);

  /// Where each one that shows in [room] stands, when they are as large as in
  /// [sizes], and how much they take together.
  ({List<(int, Offset)> places, Size size}) _placed(
    BoxConstraints room,
    List<Size> sizes,
  ) {
    for (var stays = count; stays > 0; stays--) {
      final placed = _lines(
        [
          for (var index = 0; index < stays; index++) index,
          if (stays < count || alwaysFolds) _foldOf(count - stays),
        ],
        room.maxWidth,
        sizes,
      );
      final fits =
          placed.size.width <= room.maxWidth + precisionErrorTolerance &&
          (lineSpacing == null ||
              placed.size.height <= room.maxHeight + precisionErrorTolerance);
      if (fits) return placed;
    }
    return _lines(
      switch (count) {
        0 => const [],
        1 when !alwaysFolds => const [0],
        _ => [_foldOf(count)],
      },
      room.maxWidth,
      sizes,
    );
  }

  ({List<(int, Offset)> places, Size size}) _lines(
    List<int> shown,
    double room,
    List<Size> sizes,
  ) {
    final lines = <List<int>>[];
    var end = 0.0;
    for (final index in shown) {
      final width = sizes[index].width;
      final breaks =
          lineSpacing != null &&
          end + spacing + width > room + precisionErrorTolerance;
      if (lines.isEmpty || breaks) {
        lines.add([index]);
        end = width;
      } else {
        lines.last.add(index);
        end += spacing + width;
      }
    }
    final places = <(int, Offset)>[];
    var (top, widest) = (0.0, 0.0);
    for (final (number, line) in lines.indexed) {
      if (number > 0) top += lineSpacing ?? 0;
      final height = line.map((index) => sizes[index].height).fold(0.0, max);
      var at = 0.0;
      for (final index in line) {
        final size = sizes[index];
        places.add((index, Offset(at, top + (height - size.height) / 2)));
        at += size.width + spacing;
      }
      widest = max(widest, at - spacing);
      top += height;
    }
    return (places: places, size: Size(widest, top));
  }

  List<Size> get _wishes => [
    for (final child in getChildrenAsList())
      Size(child.getMaxIntrinsicWidth(double.infinity), 0),
  ];

  double _widthIn(double room) =>
      _placed(BoxConstraints(maxWidth: room), _wishes).size.width;

  @override
  double computeMaxIntrinsicWidth(double height) => _widthIn(double.infinity);

  @override
  double computeMinIntrinsicWidth(double height) => _widthIn(0);

  @override
  double computeMinIntrinsicHeight(double width) =>
      getDryLayout(BoxConstraints(maxWidth: width)).height;

  @override
  double computeMaxIntrinsicHeight(double width) =>
      computeMinIntrinsicHeight(width);

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.constrain(
    _placed(constraints, [
      for (final child in getChildrenAsList())
        child.getDryLayout(BoxConstraints(maxWidth: constraints.maxWidth)),
    ]).size,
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
    final placed = _placed(constraints, [
      for (final child in children) child.size,
    ]);
    for (final (index, offset) in placed.places) {
      (children[index].parentData! as _FoldPlace)
        ..shown = true
        ..offset = offset;
    }
    size = constraints.constrain(placed.size);
    if (onShown == null) return;
    final stays = placed.places.where((place) => place.$1 < count).length;
    if (stays == _told) return;
    _told = stays;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (attached && _told == stays) onShown?.call(stays);
    });
  }

  Iterable<RenderBox> get _shown => getChildrenAsList().where(
    (child) => (child.parentData! as _FoldPlace).shown,
  );

  @override
  bool paintsChild(RenderBox child) => (child.parentData! as _FoldPlace).shown;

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
      (onShown == null ? getChildrenAsList().take(count) : _shown).forEach(
        visitor,
      );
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

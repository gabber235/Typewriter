import "package:typewriter_panel/typewriter_panel.dart";

/// Render surface for positioned timeline elements, tracks, and the grid.
///
/// Parent data stores content rectangles. The render object translates those
/// rectangles by the viewport offsets, paints non widget backgrounds, and
/// hit tests children in reverse paint order so the topmost element wins.
class TimelinePlane extends MultiChildRenderObjectWidget {
  const TimelinePlane({
    required this.placement,
    required this.viewport,
    required this.style,
    this.guides = const {},
    this.guideColor = Colors.transparent,
    super.key,
    super.children,
  });

  final TimelinePlacementResult placement;
  final TimelineViewport viewport;
  final TimelineStyle style;

  /// The frames to mark across all tracks, with how strongly.
  final Map<TimelineGuide, double> guides;
  final Color guideColor;

  @override
  RenderObject createRenderObject(BuildContext context) {
    return RenderTimelinePlane(
      timelinePlacement: placement,
      viewport: viewport,
      style: style,
      guides: guides,
      guideColor: guideColor,
    );
  }

  @override
  void updateRenderObject(
    BuildContext context,
    RenderTimelinePlane renderObject,
  ) {
    renderObject
      ..timelinePlacement = placement
      ..viewport = viewport
      ..style = style
      ..guides = guides
      ..guideColor = guideColor;
  }
}

/// Supplies content geometry and child background geometry to the render plane.
class TimelinePlaneChild extends ParentDataWidget<_TimelinePlaneParentData> {
  const TimelinePlaneChild({
    required this.rect,
    required this.childRect,
    required this.color,
    required super.child,
    super.key,
  });

  final Rect rect;
  final Rect? childRect;
  final Color color;

  @override
  void applyParentData(RenderObject renderObject) {
    renderObject.parentData! as _TimelinePlaneParentData
      ..rect = rect
      ..childRect = childRect
      ..color = color;
    final parent = renderObject.parent;
    if (parent is RenderObject) {
      parent.markNeedsLayout();
    }
  }

  @override
  Type get debugTypicalAncestorWidgetClass => TimelinePlane;
}

class _TimelinePlaneParentData extends ContainerBoxParentData<RenderBox> {
  Rect rect = Rect.zero;
  Rect? childRect;
  Color color = Colors.transparent;
}

/// Flutter render object that paints the timeline's non widget layers.
class RenderTimelinePlane extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _TimelinePlaneParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _TimelinePlaneParentData> {
  RenderTimelinePlane({
    required this._timelinePlacement,
    required this._viewport,
    required this._style,
    required this._guides,
    required this._guideColor,
  });

  TimelinePlacementResult _timelinePlacement;
  TimelineViewport _viewport;
  TimelineStyle _style;
  Map<TimelineGuide, double> _guides;
  Color _guideColor;

  Map<TimelineGuide, double> get guides => _guides;

  set guides(Map<TimelineGuide, double> value) {
    if (mapEquals(_guides, value)) return;
    _guides = value;
    markNeedsPaint();
  }

  Color get guideColor => _guideColor;

  set guideColor(Color value) {
    if (_guideColor == value) return;
    _guideColor = value;
    markNeedsPaint();
  }

  TimelinePlacementResult get timelinePlacement => _timelinePlacement;

  set timelinePlacement(TimelinePlacementResult value) {
    if (_timelinePlacement == value) return;
    _timelinePlacement = value;
    markNeedsLayout();
    markNeedsPaint();
  }

  set viewport(TimelineViewport value) {
    if (_viewport == value) return;
    _viewport = value;
    markNeedsLayout();
    markNeedsPaint();
  }

  TimelineViewport get viewport => _viewport;

  set style(TimelineStyle value) {
    if (_style == value) return;
    _style = value;
    markNeedsLayout();
    markNeedsPaint();
  }

  TimelineStyle get style => _style;

  @override
  void setupParentData(RenderObject child) {
    if (child.parentData is! _TimelinePlaneParentData) {
      child.parentData = _TimelinePlaneParentData();
    }
  }

  @override
  void performLayout() {
    size = constraints.biggest;
    var child = firstChild;
    while (child != null) {
      final parentData = child.parentData! as _TimelinePlaneParentData;
      child.layout(BoxConstraints.tight(parentData.rect.size));
      parentData.offset =
          parentData.rect.topLeft -
          Offset(viewport.horizontalOffset, viewport.verticalOffset);
      child = parentData.nextSibling;
    }
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final canvas = context.canvas;
    final bounds = offset & size;
    canvas.drawRect(bounds, Paint()..color = _style.palette.trackBackground);
    _paintTracks(canvas, offset);
    _paintElementBackgrounds(canvas, offset);
    _paintGrid(canvas, offset);

    defaultPaint(context, offset);
    _paintGuides(context.canvas, offset);
  }

  void _paintGuides(Canvas canvas, Offset offset) {
    for (final MapEntry(key: guide, value: shown) in _guides.entries) {
      final x =
          offset.dx +
          (guide.moment
              ? viewport.frameCenterToPixel(guide.frame)
              : viewport.frameToPixel(guide.frame)) -
          viewport.horizontalOffset;
      if (x < offset.dx || x > offset.dx + size.width) continue;
      canvas.drawLine(
        Offset(x, offset.dy),
        Offset(x, offset.dy + size.height),
        Paint()
          ..color = _guideColor.withValues(alpha: 0.9 * shown)
          ..strokeWidth = 1.5,
      );
    }
  }

  void _paintTracks(Canvas canvas, Offset offset) {
    final dividerPaint = Paint()
      ..color = _style.palette.headerDivider
      ..strokeWidth = 1;
    for (final track in _timelinePlacement.tracks) {
      final rect = Rect.fromLTWH(
        offset.dx,
        offset.dy + track.top - viewport.verticalOffset,
        size.width,
        track.height,
      );
      final screenRect = offset & size;

      if (!rect.overlaps(screenRect)) continue;
      final visibleRect = rect.intersect(screenRect);
      canvas
        ..drawRect(
          visibleRect,
          Paint()
            ..color = track.backgroundColor.withValues(
              alpha: track.backgroundColor.a * track.shown,
            ),
        )
        ..drawLine(rect.bottomLeft, rect.bottomRight, dividerPaint);
    }
  }

  void _paintElementBackgrounds(Canvas canvas, Offset offset) {
    var child = firstChild;
    while (child != null) {
      final parentData = child.parentData! as _TimelinePlaneParentData;
      final childRect = parentData.childRect;
      child = parentData.nextSibling;
      if (childRect == null) continue;
      final rect = Rect.fromLTWH(
        offset.dx + childRect.left - viewport.horizontalOffset,
        offset.dy + childRect.top - viewport.verticalOffset,
        childRect.width,
        childRect.height,
      );
      final screenRect = offset & size;

      if (!rect.overlaps(screenRect)) continue;
      final color = Color.alphaBlend(
        parentData.color.withValues(alpha: 0.25),
        style.palette.trackBackground,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, Radius.circular(8)),
        Paint()..color = color,
      );
    }
  }

  void _paintGrid(Canvas canvas, Offset offset) {
    // The ruler has the steps between them.
    final majorStep = _style.tickStep(
      _viewport.pixelsPerFrame,
      _style.gridMajorMinSpacing,
    );
    final start = (_viewport.visibleStartFrame ~/ majorStep) * majorStep;
    final paint = Paint()
      ..color = _style.palette.gridMinor
      ..strokeWidth = 1;
    for (
      var frame = start;
      frame <= _viewport.visibleEndFrame + majorStep;
      frame += majorStep
    ) {
      final x =
          offset.dx + _viewport.frameToPixel(frame) - viewport.horizontalOffset;
      canvas.drawLine(
        Offset(x, offset.dy),
        Offset(x, offset.dy + size.height),
        paint,
      );
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    final children = <RenderBox>[];
    var child = firstChild;
    while (child != null) {
      children.add(child);
      final parentData = child.parentData! as _TimelinePlaneParentData;
      child = parentData.nextSibling;
    }

    for (final child in children.reversed) {
      final parentData = child.parentData! as _TimelinePlaneParentData;
      if (result.addWithPaintOffset(
        offset: parentData.offset,
        position: position,
        hitTest: (result, transformed) =>
            child.hitTest(result, position: transformed),
      )) {
        return true;
      }
    }
    return false;
  }
}

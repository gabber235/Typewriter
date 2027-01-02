import "package:typewriter_panel/typewriter_panel.dart";

enum TitledSlot { title, end, control }

/// A control with its [title], and [end] at the end of the line with the title.
///
/// The control stands below the title, or beside it when [beside] says how wide
/// it wants to be and the title has room left. Where a line gets so long that
/// the eye loses its way, it stays below.
class TitledControl
    extends SlottedMultiChildRenderObjectWidget<TitledSlot, RenderBox> {
  const TitledControl({
    required this.control,
    this.title,
    this.end,
    this.beside,
    super.key,
  });

  final Widget? title;
  final Widget control;
  final Widget? end;
  final double? beside;

  @override
  Iterable<TitledSlot> get slots => TitledSlot.values;

  @override
  Widget? childForSlot(TitledSlot slot) => switch (slot) {
    TitledSlot.title => title,
    TitledSlot.end => end,
    TitledSlot.control => control,
  };

  @override
  RenderTitledControl createRenderObject(BuildContext context) =>
      RenderTitledControl(
        beside: beside,
        direction: Directionality.of(context),
      );

  @override
  void updateRenderObject(
    BuildContext context,
    RenderTitledControl renderObject,
  ) => renderObject
    ..beside = beside
    ..direction = Directionality.of(context);
}

class RenderTitledControl extends RenderBox
    with SlottedContainerRenderObjectMixin<TitledSlot, RenderBox> {
  RenderTitledControl({required this._beside, required this._direction});

  /// Past this the value would stand too far from its name.
  static const _widest = 560.0;
  static const _between = 12.0;

  /// A control higher than this has more lines, so the title stays at the first.
  static const _oneLine = 44.0;

  double? _beside;
  double? get beside => _beside;
  set beside(double? value) {
    if (value == _beside) return;
    _beside = value;
    markNeedsLayout();
  }

  TextDirection _direction;
  TextDirection get direction => _direction;
  set direction(TextDirection value) {
    if (value == _direction) return;
    _direction = value;
    markNeedsLayout();
  }

  RenderBox? get _title => childForSlot(TitledSlot.title);
  RenderBox? get _end => childForSlot(TitledSlot.end);
  RenderBox get _control => childForSlot(TitledSlot.control)!;

  @override
  Iterable<RenderBox> get children => [
    ?_title,
    ?_end,
    ?childForSlot(TitledSlot.control),
  ];

  /// How wide the control is beside its title, or null when it goes below.
  double? _besideIn(double width, double end) {
    final wanted = _beside;
    final title = _title;
    if (wanted == null || title == null || !width.isFinite || width > _widest) {
      return null;
    }
    final words = title.getMaxIntrinsicWidth(double.infinity);
    return words + _between + wanted + end <= width ? wanted : null;
  }

  double _below({required bool hasEnd}) => hasEnd ? 2 : 6;

  @override
  double computeMinIntrinsicWidth(double height) => max(
    _control.getMinIntrinsicWidth(double.infinity),
    _title?.getMinIntrinsicWidth(double.infinity) ?? 0,
  );

  @override
  double computeMaxIntrinsicWidth(double height) => max(
    _control.getMaxIntrinsicWidth(double.infinity),
    (_title?.getMaxIntrinsicWidth(double.infinity) ?? 0) +
        (_end?.getMaxIntrinsicWidth(double.infinity) ?? 0),
  );

  double _intrinsicHeight(
    double width,
    double Function(RenderBox child, double width) heightOf,
  ) {
    final title = _title;
    final endWidth = _end?.getMaxIntrinsicWidth(double.infinity) ?? 0;
    final endHeight = _end == null ? 0.0 : heightOf(_end!, endWidth);
    if (_besideIn(width, endWidth) case final wide?) {
      return max(
        heightOf(_control, wide),
        max(heightOf(title!, width - wide - endWidth - _between), endHeight),
      );
    }
    final control = heightOf(_control, width);
    if (title == null) return control;
    final line = max(heightOf(title, max(0, width - endWidth)), endHeight);
    return control <= 0 ? line : line + _below(hasEnd: endHeight > 0) + control;
  }

  @override
  double computeMinIntrinsicHeight(double width) => _intrinsicHeight(
    width,
    (child, width) => child.getMinIntrinsicHeight(width),
  );

  @override
  double computeMaxIntrinsicHeight(double width) => _intrinsicHeight(
    width,
    (child, width) => child.getMaxIntrinsicHeight(width),
  );

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      _arrange(constraints, ChildLayoutHelper.dryLayoutChild, null);

  @override
  void performLayout() => size = _arrange(
    constraints,
    ChildLayoutHelper.layoutChild,
    (child, offset) => (child.parentData! as BoxParentData).offset = offset,
  );

  Size _arrange(
    BoxConstraints constraints,
    ChildLayouter layout,
    void Function(RenderBox child, Offset offset)? place,
  ) {
    final width = constraints.maxWidth;
    final title = _title;
    final end = _end;
    final endSize = end == null
        ? Size.zero
        : layout(end, BoxConstraints(maxWidth: width));
    if (_besideIn(width, endSize.width) case final wide?) {
      final control = layout(_control, BoxConstraints.tightFor(width: wide));
      final words = layout(
        title!,
        BoxConstraints(maxWidth: width - wide - endSize.width - _between),
      );
      final line = max(
        min(control.height, _oneLine),
        max(words.height, endSize.height),
      );
      void put(RenderBox child, double start, Size size, double top) =>
          place?.call(child, Offset(_from(start, size.width, width), top));
      put(title, 0, words, (line - words.height) / 2);
      put(
        _control,
        width - endSize.width - wide,
        control,
        max(0, (line - control.height) / 2),
      );
      if (end != null) {
        put(end, width - endSize.width, endSize, (line - endSize.height) / 2);
      }
      return constraints.constrain(Size(width, max(line, control.height)));
    }
    final each = BoxConstraints(
      minWidth: width.isFinite ? width : 0,
      maxWidth: width,
    );
    if (title == null) {
      final control = layout(_control, each);
      place?.call(_control, Offset.zero);
      if (end != null) place?.call(end, Offset.zero);
      return constraints.constrain(control);
    }
    final words = layout(
      title,
      BoxConstraints(maxWidth: max(0, width - endSize.width)),
    );
    final line = max(words.height, endSize.height);
    final control = layout(_control, each);
    final whole = width.isFinite
        ? width
        : max(control.width, words.width + endSize.width);
    place?.call(
      title,
      Offset(_from(0, words.width, whole), (line - words.height) / 2),
    );
    if (end != null) {
      place?.call(
        end,
        Offset(
          _from(whole - endSize.width, endSize.width, whole),
          (line - endSize.height) / 2,
        ),
      );
    }
    final top = control.height <= 0
        ? line
        : line + _below(hasEnd: endSize.height > 0);
    place?.call(_control, Offset(0, top));
    return constraints.constrain(Size(whole, top + control.height));
  }

  double _from(double start, double width, double whole) =>
      switch (_direction) {
        TextDirection.ltr => start,
        TextDirection.rtl => whole - start - width,
      };

  @override
  void paint(PaintingContext context, Offset offset) {
    for (final child in children) {
      context.paintChild(
        child,
        (child.parentData! as BoxParentData).offset + offset,
      );
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    for (final child in children.toList().reversed) {
      final at = (child.parentData! as BoxParentData).offset;
      final hit = result.addWithPaintOffset(
        offset: at,
        position: position,
        hitTest: (result, moved) => child.hitTest(result, position: moved),
      );
      if (hit) return true;
    }
    return false;
  }
}

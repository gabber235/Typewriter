import "package:typewriter_panel/typewriter_panel.dart";

// ignore_for_file: library_private_types_in_public_api

enum _ElementSlot { leading, center, suffix }

/// Lays out a leading control, optional centered content, and optional suffix.
///
/// The center and suffix are progressively omitted when the incoming width
/// cannot preserve the configured minimum center width. The render object owns
/// that responsive decision, so callers do not need separate breakpoint trees.
/// A finite maximum width is required. The suffix is shown only alongside the
/// center. Hidden children stay mounted while paint, pointer hits and focus
/// participation are suppressed. A hidden suffix also leaves the semantics
/// tree; a hidden center keeps naming the layout for assistive technology,
/// without offering its actions, because it is the leading control's label.
class AdaptiveLeadingLayout
    extends SlottedMultiChildRenderObjectWidget<_ElementSlot, RenderBox> {
  const AdaptiveLeadingLayout({
    required this.leading,
    this.center,
    this.suffix,
    this.padding = EdgeInsets.zero,
    this.compactPadding,
    this.minCenterWidth = 30.0,
    this.gap = 8.0,
    this.alignment = CrossAxisAlignment.center,
    super.key,
  }) : assert(minCenterWidth >= 0 && minCenterWidth != double.infinity),
       assert(gap >= 0 && gap != double.infinity),
       assert(
         alignment == CrossAxisAlignment.center ||
             alignment == CrossAxisAlignment.start,
       );

  final Widget leading;
  final Widget? center;
  final Widget? suffix;
  final EdgeInsets padding;
  final EdgeInsets? compactPadding;
  final double minCenterWidth;
  final double gap;

  /// Whether the slots stand beside each other in the middle or at the top.
  final CrossAxisAlignment alignment;

  @override
  Iterable<_ElementSlot> get slots => _ElementSlot.values;

  @override
  Widget? childForSlot(_ElementSlot slot) {
    return switch (slot) {
      // It always shows.
      _ElementSlot.leading => leading,
      _ElementSlot.center =>
        center == null
            ? null
            : _AdaptiveSlot(
                visible: false,
                labelsWhenHidden: true,
                child: center!,
              ),
      _ElementSlot.suffix =>
        suffix == null ? null : _AdaptiveSlot(visible: false, child: suffix!),
    };
  }

  @override
  SlottedContainerRenderObjectMixin<_ElementSlot, RenderBox> createRenderObject(
    BuildContext context,
  ) {
    return _RenderAdaptiveLeadingLayout(
      padding: padding,
      compactPadding: compactPadding ?? padding,
      minCenterWidth: minCenterWidth,
      gap: gap,
      alignment: alignment,
    );
  }

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderAdaptiveLeadingLayout renderObject,
  ) {
    renderObject
      ..padding = padding
      ..compactPadding = compactPadding ?? padding
      ..minCenterWidth = minCenterWidth
      ..gap = gap
      ..alignment = alignment;
  }
}

class _RenderAdaptiveLeadingLayout extends RenderBox
    with SlottedContainerRenderObjectMixin<_ElementSlot, RenderBox> {
  _RenderAdaptiveLeadingLayout({
    required this._padding,
    required this._compactPadding,
    required this._minCenterWidth,
    required this._gap,
    required this._alignment,
  });

  EdgeInsets _padding;
  EdgeInsets get padding => _padding;
  set padding(EdgeInsets value) {
    if (_padding == value) return;
    _padding = value;
    markNeedsLayout();
  }

  EdgeInsets _compactPadding;
  EdgeInsets get compactPadding => _compactPadding;
  set compactPadding(EdgeInsets value) {
    if (_compactPadding == value) return;
    _compactPadding = value;
    markNeedsLayout();
  }

  double _minCenterWidth;
  double get minCenterWidth => _minCenterWidth;
  set minCenterWidth(double value) {
    if (_minCenterWidth == value) return;
    _minCenterWidth = value;
    markNeedsLayout();
  }

  double _gap;
  double get gap => _gap;
  set gap(double value) {
    if (_gap == value) return;
    _gap = value;
    markNeedsLayout();
  }

  CrossAxisAlignment _alignment;
  CrossAxisAlignment get alignment => _alignment;
  set alignment(CrossAxisAlignment value) {
    if (_alignment == value) return;
    _alignment = value;
    markNeedsLayout();
  }

  bool _showCenter = false;
  bool _showSuffix = false;

  @override
  void performLayout() {
    if (!constraints.hasBoundedWidth) {
      final zero = BoxConstraints.tight(Size.zero);
      for (final slot in _ElementSlot.values) {
        childForSlot(slot)?.layout(zero);
      }
      size = constraints.constrain(Size.zero);
      throw FlutterError(
        "AdaptiveLeadingLayout requires finite maximum width.",
      );
    }
    final leadingChild = childForSlot(_ElementSlot.leading);
    final centerChild = childForSlot(_ElementSlot.center);
    final suffixChild = childForSlot(_ElementSlot.suffix);
    final availableWidth = constraints.maxWidth;

    Size layOut(RenderBox? child, double width) => child == null
        ? Size.zero
        : (child..layout(
                BoxConstraints(
                  maxWidth: width,
                  maxHeight: constraints.maxHeight,
                ),
                parentUsesSize: true,
              ))
              .size;

    final leadingSize = layOut(leadingChild, availableWidth);
    final suffixSize = layOut(suffixChild, availableWidth);
    final besideLeading =
        availableWidth - _padding.horizontal - leadingSize.width - _gap;
    final besideSuffix = besideLeading - suffixSize.width - _gap;

    final previousShowCenter = _showCenter;
    final previousShowSuffix = _showSuffix;
    _showCenter = centerChild != null && besideLeading >= _minCenterWidth;
    _showSuffix =
        suffixChild != null && _showCenter && besideSuffix >= _minCenterWidth;
    final centerSize = layOut(
      centerChild,
      _showSuffix
          ? besideSuffix
          : _showCenter
          ? besideLeading
          : availableWidth,
    );
    final activePadding = _showCenter ? _padding : _compactPadding;

    (centerChild as _RenderAdaptiveSlot?)?.visible = _showCenter;
    (suffixChild as _RenderAdaptiveSlot?)?.visible = _showSuffix;
    if (previousShowCenter != _showCenter ||
        previousShowSuffix != _showSuffix) {
      markNeedsSemanticsUpdate();
    }

    final visibleHeight = [
      leadingSize.height,
      if (_showCenter) centerSize.height,
      if (_showSuffix) suffixSize.height,
    ].reduce(max);
    size = constraints.constrain(
      Size(
        availableWidth,
        constraints.hasTightHeight
            ? constraints.maxHeight
            : visibleHeight + activePadding.vertical,
      ),
    );

    void place(RenderBox? child, double x) {
      if (child == null) return;
      (child.parentData! as BoxParentData).offset = Offset(
        x,
        _alignment == CrossAxisAlignment.start
            ? activePadding.top
            : (size.height - child.size.height) / 2,
      );
    }

    if (_showCenter) {
      final start = activePadding.left + leadingSize.width + _gap;
      final end = _showSuffix
          ? size.width - activePadding.right - suffixSize.width - _gap
          : size.width - activePadding.right;
      place(leadingChild, activePadding.left);
      place(
        centerChild,
        ((size.width - centerSize.width) / 2).clamp(
          start,
          max(start, end - centerSize.width),
        ),
      );
      place(suffixChild, size.width - activePadding.right - suffixSize.width);
      return;
    }
    final middle =
        activePadding.left +
        (size.width - activePadding.horizontal - leadingSize.width) / 2;
    place(leadingChild, middle);
    // The hidden center still labels the layout, so it sits over the leading
    // control rather than wherever it was last shown.
    place(centerChild, middle);
    place(suffixChild, middle);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final leadingChild = childForSlot(_ElementSlot.leading);
    final centerChild = childForSlot(_ElementSlot.center);
    final suffixChild = childForSlot(_ElementSlot.suffix);

    if (leadingChild != null) {
      final childParentData = leadingChild.parentData! as BoxParentData;
      context.paintChild(leadingChild, childParentData.offset + offset);
    }

    if (_showCenter && centerChild != null) {
      final childParentData = centerChild.parentData! as BoxParentData;
      context.paintChild(centerChild, childParentData.offset + offset);
    }

    if (_showSuffix && suffixChild != null) {
      final childParentData = suffixChild.parentData! as BoxParentData;
      context.paintChild(suffixChild, childParentData.offset + offset);
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    final leadingChild = childForSlot(_ElementSlot.leading);
    final centerChild = childForSlot(_ElementSlot.center);
    final suffixChild = childForSlot(_ElementSlot.suffix);

    for (final child in [
      if (_showSuffix && suffixChild != null) suffixChild,
      if (_showCenter && centerChild != null) centerChild,
      ?leadingChild,
    ]) {
      final childParentData = child.parentData! as BoxParentData;
      final isHit = result.addWithPaintOffset(
        offset: childParentData.offset,
        position: position,
        hitTest: (result, transformed) {
          return child.hitTest(result, position: transformed);
        },
      );
      if (isHit) return true;
    }

    return false;
  }

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    final leadingChild = childForSlot(_ElementSlot.leading);
    final centerChild = childForSlot(_ElementSlot.center);
    final suffixChild = childForSlot(_ElementSlot.suffix);
    if (leadingChild != null) visitor(leadingChild);
    if (centerChild != null) visitor(centerChild);
    if (_showSuffix && suffixChild != null) visitor(suffixChild);
  }
}

class _AdaptiveSlot extends StatefulWidget {
  const _AdaptiveSlot({
    required this.visible,
    required this.child,
    this.labelsWhenHidden = false,
  });

  final bool visible;

  /// Whether the slot stays in the semantics tree while hidden, with its
  /// actions blocked, so its text keeps naming the layout.
  final bool labelsWhenHidden;
  final Widget child;

  @override
  State<_AdaptiveSlot> createState() => _AdaptiveSlotState();
}

class _AdaptiveSlotState extends State<_AdaptiveSlot> {
  late bool _visible = widget.visible;
  final FocusNode _focusNode = FocusNode(
    debugLabel: "AdaptiveLeadingLayout slot",
  );

  void _setVisible(bool value) {
    if (!mounted || _visible == value) return;
    if (!value && _focusNode.hasFocus) _focusNode.unfocus();
    setState(() => _visible = value);
  }

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _AdaptiveSlotRenderWidget(
      visible: widget.visible,
      onVisibilityChanged: _setVisible,
      child: Focus(
        focusNode: _focusNode,
        canRequestFocus: _visible,
        descendantsAreFocusable: _visible,
        child: ExcludeSemantics(
          excluding: !_visible && !widget.labelsWhenHidden,
          child: IgnorePointer(ignoring: !_visible, child: widget.child),
        ),
      ),
    );
  }
}

class _AdaptiveSlotRenderWidget extends SingleChildRenderObjectWidget {
  const _AdaptiveSlotRenderWidget({
    required this.visible,
    required this.onVisibilityChanged,
    required super.child,
  });

  final bool visible;
  final ValueChanged<bool> onVisibilityChanged;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderAdaptiveSlot(visible, onVisibilityChanged);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderAdaptiveSlot renderObject,
  ) {
    renderObject.onVisibilityChanged = onVisibilityChanged;
  }
}

class _RenderAdaptiveSlot extends RenderProxyBox {
  _RenderAdaptiveSlot(this._visible, this.onVisibilityChanged);

  ValueChanged<bool> onVisibilityChanged;

  bool _visible;
  bool _visibilityCallbackScheduled = false;
  bool get visible => _visible;
  set visible(bool value) {
    if (_visible == value) return;
    _visible = value;
    markNeedsSemanticsUpdate();
    if (_visibilityCallbackScheduled) return;
    _visibilityCallbackScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _visibilityCallbackScheduled = false;
      if (attached) onVisibilityChanged(_visible);
    });
  }
}

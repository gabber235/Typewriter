part of "../portable_presentation_renderer.dart";

/// The space between the edge of an open picker, its query and its choices.
const _pickerInset = 6.0;

/// How long a picker takes to open and to close.
const _pickerOpening = Duration(milliseconds: 260);
const _pickerClosing = Duration(milliseconds: 210);

/// How long one part of an open picker takes to change in place.
const _pickerChange = Duration(milliseconds: 180);

/// Whether controls keep the room a finger needs.
bool get _touchTargets => switch (defaultTargetPlatform) {
  TargetPlatform.android ||
  TargetPlatform.iOS ||
  TargetPlatform.fuchsia => true,
  _ => false,
};

/// Whether text is enlarged so far that it needs more than one line.
bool _enlargedText(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(10) > 13;

extension on AnimationController {
  /// Moves to open or closed from wherever the picker is now, so turning
  /// around halfway never jumps.
  void travelTo(BuildContext context, {required bool open}) {
    final target = open ? 1.0 : 0.0;
    if (MediaQuery.disableAnimationsOf(context)) {
      value = target;
      return;
    }
    final full = open ? _pickerOpening : _pickerClosing;
    // A short way back takes less time, but never so little that it snaps.
    final duration = full * max((target - value).abs(), 0.5);
    unawaited(
      open
          ? animateTo(target, duration: duration, curve: Curves.fastOutSlowIn)
          : animateBack(
              target,
              duration: duration,
              curve: Curves.fastOutSlowIn,
            ),
    );
  }
}

/// The fills of a picker, from the one of its closed field to those of its
/// open surface and the query on it.
///
/// They tint the surface the picker lies on, so the steps between them stay
/// the same small ones on every surface. An authored fill replaces them.
final class _PickerFills {
  const _PickerFills({
    required this.closed,
    required this.open,
    required this.query,
  });

  factory _PickerFills.resolve(
    BuildContext context, {
    Color? field,
    Color? popup,
  }) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final tint = Color.lerp(
      context.colors.contentPrimary,
      context.colors.contentBrand,
      0.3,
    )!;
    Color over(Color surface, double strength) =>
        Color.alphaBlend(tint.withValues(alpha: strength), surface);
    final surface = Surface.colorOf(context);
    return _PickerFills(
      closed: field ?? over(surface, dark ? 0.12 : 0.065),
      open: popup ?? field ?? over(surface, dark ? 0.06 : 0.035),
      query: switch ((field, popup)) {
        (null, _) => over(surface, dark ? 0.16 : 0.10),
        (final field?, null) => over(field, dark ? 0.10 : 0.07),
        (final field?, _) => field,
      },
    );
  }

  final Color closed;
  final Color open;
  final Color query;
}

/// The query and choices of an open picker.
final class _OpenPicker {
  const _OpenPicker({
    required this.query,
    required this.results,
    required this.fills,
  });

  final Widget query;
  final Widget results;
  final _PickerFills fills;
}

/// One surface that is a plain field while closed and grows into a query with
/// its choices.
///
/// [progress] drives every part: the fills, the inset around the query, the
/// height, the fades and the chevron. The width never changes. The [summary]
/// and [picker] are absent once the other has fully taken over.
class _PickerShell extends StatelessWidget {
  const _PickerShell({
    required this.progress,
    required this.open,
    required this.above,
    required this.focused,
    required this.closedFill,
    required this.style,
    required this.summary,
    required this.picker,
    required this.leading,
    required this.trailing,
    required this.indicator,
    required this.onClose,
    super.key,
  });

  final Animation<double> progress;

  /// Whether the picker is open or on its way there.
  final bool open;

  /// Whether the choices stand above the query.
  final bool above;

  /// Whether the closed field has the keyboard.
  final bool focused;
  final Color closedFill;
  final _PortableControlStyle style;
  final Widget? summary;
  final _OpenPicker? picker;

  /// Authored controls beside the value, which stay in place throughout.
  final Widget? leading;
  final Widget? trailing;

  /// Takes the place of the chevron of a field that cannot open.
  final Widget? indicator;
  final VoidCallback onClose;

  static double get _controlSize => _touchTargets ? 44 : 30;

  /// The room the chevron takes from the text beside it.
  static double get chevronRoom => _controlSize + 6;

  @override
  Widget build(BuildContext context) {
    final shape = style.decoration.border;
    final radius = switch (shape) {
      OutlineInputBorder(:final borderRadius) => borderRadius,
      UnderlineInputBorder(:final borderRadius) => borderRadius,
      null => BorderRadius.circular(10),
      _ => BorderRadius.zero,
    };
    final innerRadius = radius - BorderRadius.circular(3);
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    final picker = this.picker;
    final openFill = picker?.fills.open ?? closedFill;
    final queryFill = picker?.fills.query ?? closedFill;

    // Both labels occupy the same space. Finish fading one before the other
    // appears, including when a gesture reverses the transition.
    const swap = 0.35;
    final value = _PickerValue(
      progress: progress,
      summary: summary == null
          ? null
          : _present(
              shown: !open,
              opacity: ReverseAnimation(progress)
                  .drive(CurveTween(curve: const Interval(1 - swap, 1))),
              child: Surface(color: closedFill, child: summary!),
            ),
      query: picker == null
          ? null
          : _present(
              shown: open,
              opacity: progress.drive(
                CurveTween(curve: const Interval(swap, 0.85)),
              ),
              child: Surface(color: picker.fills.query, child: picker.query),
            ),
    );

    final chevron = AnimatedBuilder(
      animation: progress,
      builder: (context, icon) => IconTheme.merge(
        data: IconThemeData(
          size: 20,
          color:
              style.iconColor ??
              Color.lerp(
                context.colors.contentSecondary,
                context.colors.contentBrand,
                progress.value,
              ),
        ),
        child: RotationTransition(
          turns: progress.drive(Tween(begin: 0, end: 0.5)),
          child: icon,
        ),
      ),
      child: const Icon(Icons.keyboard_arrow_down_rounded),
    );

    final bar = AnimatedBuilder(
      animation: progress,
      child: value,
      builder: (context, value) => DecoratedBox(
        decoration: BoxDecoration(
          color: Color.lerp(
            queryFill.withValues(alpha: 0),
            queryFill,
            progress.value,
          ),
          borderRadius: innerRadius,
        ),
        child: Stack(
          children: [
            value!,
            PositionedDirectional(
              top: 0,
              bottom: 0,
              // Keeps the chevron in place while the inset moves in.
              end: indicator == null ? 7 - 5 * progress.value : 7,
              width: _controlSize,
              child: Center(
                child:
                    indicator ??
                    _present(
                      shown: open,
                      child: _PickerButton(
                        tooltip: "Close picker",
                        onPressed: onClose,
                        icon: chevron,
                      ),
                    ),
              ),
            ),
          ],
        ),
      ),
    );

    final field = AnimatedBuilder(
      animation: progress,
      child: _entryComposition(
        leading: leading,
        trailing: trailing,
        child: bar,
      ),
      builder: (context, bar) => Padding(
        padding:
            EdgeInsets.fromLTRB(
              _pickerInset,
              above ? 0 : _pickerInset,
              _pickerInset,
              above ? _pickerInset : 0,
            ) *
            progress.value,
        child: bar,
      ),
    );

    final results = picker == null
        ? null
        : Flexible(
            child: AnimatedBuilder(
              animation: progress,
              builder: (context, results) => Align(
                alignment: above
                    ? AlignmentDirectional.bottomStart
                    : AlignmentDirectional.topStart,
                heightFactor: progress.value,
                child: results,
              ),
              child: _present(
                shown: open,
                opacity: progress.drive(
                  CurveTween(curve: const Interval(0.2, 0.9)),
                ),
                child: Surface(
                  color: openFill,
                  child: AnimatedSize(
                    duration: reducedMotion ? Duration.zero : _pickerChange,
                    curve: Curves.easeInOutCubic,
                    alignment: above
                        ? AlignmentDirectional.bottomStart
                        : AlignmentDirectional.topStart,
                    child: picker.results,
                  ),
                ),
              ),
            ),
          );

    return AnimatedContainer(
      duration: reducedMotion ? Duration.zero : 120.ms,
      foregroundDecoration: BoxDecoration(
        borderRadius: radius,
        border: Border.fromBorderSide(
          FocusHighlight.focusBorder(
            context,
            focused && !open ? FocusType.focus : FocusType.none,
          ),
        ),
      ),
      child: AnimatedBuilder(
        animation: progress,
        builder: (context, content) => Material(
          color: Color.lerp(closedFill, openFill, progress.value),
          shape: shape ?? RoundedRectangleBorder(borderRadius: radius),
          clipBehavior: Clip.antiAlias,
          child: content,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (above) ?results,
            KeyedSubtree(key: const ValueKey("field"), child: field),
            if (!above) ?results,
          ],
        ),
      ),
    );
  }

  /// Shows [child] at [opacity]. While not [shown] it is only seen on its way
  /// out: it takes no pointer, keyboard or assistive technology.
  Widget _present({
    required bool shown,
    required Widget child,
    Animation<double> opacity = kAlwaysCompleteAnimation,
  }) => IgnorePointer(
    ignoring: !shown,
    child: ExcludeSemantics(
      excluding: !shown,
      child: ExcludeFocus(
        excluding: !shown,
        child: FadeTransition(
          opacity: opacity,
          alwaysIncludeSemantics: true,
          child: child,
        ),
      ),
    ),
  );
}

/// A small icon action inside the field of a picker.
///
/// Tab skips it, since Escape and the text field offer the same action.
class _PickerButton extends StatelessWidget {
  const _PickerButton({
    required this.tooltip,
    required this.onPressed,
    required this.icon,
  });

  final String tooltip;
  final VoidCallback onPressed;
  final Widget icon;

  @override
  Widget build(BuildContext context) => ExcludeFocus(
    child: IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      padding: EdgeInsets.zero,
      iconSize: 18,
      constraints: BoxConstraints.tight(Size.square(_PickerShell._controlSize)),
      style: IconButton.styleFrom(
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      ),
      icon: icon,
    ),
  );
}

/// The end of the query: authored content, then the clear button while there
/// is something to clear. The room of the button stays, so the text beside it
/// never moves.
class _PickerQueryEnd extends StatelessWidget {
  const _PickerQueryEnd({required this.clear, required this.suffix});

  final VoidCallback? clear;
  final Widget? suffix;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      ?suffix,
      SizedBox.square(
        dimension: _PickerShell._controlSize,
        child: AnimatedSwitcher(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : 120.ms,
          child: switch (clear) {
            null => null,
            final clear => _PickerButton(
              tooltip: "Clear search",
              onPressed: clear,
              icon: Icon(
                Icons.close_rounded,
                color: context.colors.contentSecondary,
              ),
            ),
          },
        ),
      ),
      SizedBox(width: _PickerShell.chevronRoom),
    ],
  );
}

enum _PickerValueSlot { summary, query }

/// Lays the closed value and the query over each other, centered on one line,
/// and takes a height between theirs.
class _PickerValue
    extends SlottedMultiChildRenderObjectWidget<_PickerValueSlot, RenderBox> {
  const _PickerValue({
    required this.progress,
    required this.summary,
    required this.query,
  });

  final Animation<double> progress;
  final Widget? summary;
  final Widget? query;

  @override
  Iterable<_PickerValueSlot> get slots => _PickerValueSlot.values;

  @override
  Widget? childForSlot(_PickerValueSlot slot) => switch (slot) {
    _PickerValueSlot.summary => summary,
    _PickerValueSlot.query => query,
  };

  @override
  _RenderPickerValue createRenderObject(BuildContext context) =>
      _RenderPickerValue(progress);

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _RenderPickerValue renderObject,
  ) => renderObject.progress = progress;
}

class _RenderPickerValue extends RenderBox
    with SlottedContainerRenderObjectMixin<_PickerValueSlot, RenderBox> {
  _RenderPickerValue(this._progress);

  Animation<double> _progress;
  Animation<double> get progress => _progress;
  set progress(Animation<double> value) {
    if (value == _progress) return;
    if (attached) {
      _progress.removeListener(markNeedsLayout);
      value.addListener(markNeedsLayout);
    }
    _progress = value;
    markNeedsLayout();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _progress.addListener(markNeedsLayout);
  }

  @override
  void detach() {
    _progress.removeListener(markNeedsLayout);
    super.detach();
  }

  RenderBox? get _summary => childForSlot(_PickerValueSlot.summary);
  RenderBox? get _query => childForSlot(_PickerValueSlot.query);

  @override
  Iterable<RenderBox> get children => [?_summary, ?_query];

  double _between(double Function(RenderBox child) extent) =>
      switch ((_summary, _query)) {
        (final summary?, final query?) => lerpDouble(
          extent(summary),
          extent(query),
          _progress.value,
        )!,
        (final only?, null) || (null, final only?) => extent(only),
        (null, null) => 0,
      };

  double _widest(double Function(RenderBox child) extent) =>
      children.map(extent).fold(0, max);

  BoxConstraints _childConstraints(BoxConstraints constraints) =>
      BoxConstraints(
        minWidth: constraints.minWidth,
        maxWidth: constraints.maxWidth,
        maxHeight: constraints.maxHeight,
      );

  @override
  double computeMinIntrinsicWidth(double height) =>
      _widest((child) => child.getMinIntrinsicWidth(height));

  @override
  double computeMaxIntrinsicWidth(double height) =>
      _widest((child) => child.getMaxIntrinsicWidth(height));

  @override
  double computeMinIntrinsicHeight(double width) =>
      _between((child) => child.getMinIntrinsicHeight(width));

  @override
  double computeMaxIntrinsicHeight(double width) =>
      _between((child) => child.getMaxIntrinsicHeight(width));

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final inner = _childConstraints(constraints);
    return constraints.constrain(
      Size(
        _widest((child) => child.getDryLayout(inner).width),
        _between((child) => child.getDryLayout(inner).height),
      ),
    );
  }

  @override
  void performLayout() {
    final inner = _childConstraints(constraints);
    for (final child in children) {
      child.layout(inner, parentUsesSize: true);
    }
    size = constraints.constrain(
      Size(
        _widest((child) => child.size.width),
        _between((child) => child.size.height),
      ),
    );
    for (final child in children) {
      (child.parentData! as BoxParentData).offset = Offset(
        0,
        (size.height - child.size.height) / 2,
      );
    }
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    for (final child in children) {
      context.paintChild(
        child,
        offset + (child.parentData! as BoxParentData).offset,
      );
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      children.any(
        (child) => result.addWithPaintOffset(
          offset: (child.parentData! as BoxParentData).offset,
          position: position,
          hitTest: (result, transformed) =>
              child.hitTest(result, position: transformed),
        ),
      );
}

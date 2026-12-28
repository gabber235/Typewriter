import "package:typewriter_panel/typewriter_panel.dart";

/// Reads the dimension controlled by a [DragHandle].
typedef SizeGetter = double Function();

/// Receives each bounded dimension produced by a drag.
typedef SizeChanged = void Function(double size);

/// Converts the drag start dimension and logical pixel delta into a dimension.
typedef SizeResolver = double Function(double startSize, double delta);

/// Resizes an owner supplied dimension through dragging and keyboard actions.
///
/// Arrow keys on a focused handle move focus like anywhere else, so a handle
/// never traps directional navigation. Enter or Space starts keyboard
/// resizing: the arrows along [axis] then resize, Home and End jump to the
/// bounds, and Escape, Enter or leaving the handle ends it. A double click, or
/// a key while resizing, brings [normalSize] back. Assistive
/// technology hears whether the handle is resizing through its hint.
///
/// The bar is short and quiet under the mouse, takes the focus color with the
/// keyboard, and grows in that color for as long as the user holds it, with
/// the mouse or while keyboard resizing is on.
///
/// The handle owns only the gesture session and cursor override. The caller
/// remains authoritative for the resized value through [getSize] and
/// [onSizeChange]. Bounds are applied before each size update, and the cursor
/// is reset when the drag ends.
class DragHandle extends HookConsumerWidget {
  const DragHandle({
    required this.axis,
    required this.getSize,
    required this.onSizeChange,
    required this.normalSize,
    required this.semanticLabel,
    this.minSize,
    this.maxSize,
    this.sizeResolver,
    this.hitThickness = 16,
    this.onDragStart,
    this.onDragEnd,
    super.key,
  });

  static const _keyboardStep = 8.0;
  static const _thickness = 3.0;

  /// The share of the room that the bar takes at most, and its longest length.
  static const _extent = (share: 0.9, longest: 100.0);

  /// The drag direction.
  final Axis axis;

  /// Returns the current size of the resizable area.
  final SizeGetter getSize;

  /// Called with the clamped new size when the user drags the handle.
  final SizeChanged onSizeChange;

  /// The size the area has before anyone resizes it.
  final double normalSize;

  /// Optional minimum size when dragging.
  final double? minSize;

  /// Optional maximum size when dragging.
  final double? maxSize;

  /// Maps the starting size and drag delta (in logical pixels along [axis]) to a new size.
  ///
  /// Defaults to `(start, delta) => start + delta`.
  /// Provide a custom resolver to invert behavior or implement nonlinear scaling.
  final SizeResolver? sizeResolver;

  final String semanticLabel;

  /// The interactive hit area thickness along the resize [axis].
  final double hitThickness;

  /// Optional callback when a drag starts.
  final VoidCallback? onDragStart;

  /// Optional callback when a drag stops.
  final VoidCallback? onDragEnd;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hovering = useState(false);
    final focused = useState(false);
    final focusNode = useFocusNode();
    final resizing = useState(false);
    useEffect(() {
      void endOnBlur() {
        if (!focusNode.hasFocus) resizing.value = false;
      }

      focusNode.addListener(endOnBlur);
      return () => focusNode.removeListener(endOnBlur);
    }, [focusNode]);
    final startSize = useState(0.0);
    final startPosition = useState(Offset.zero);
    final isDragging = useState(false);

    final resize = DimensionResizeOperation(
      getSize: getSize,
      onSizeChange: onSizeChange,
      minSize: minSize,
      maxSize: maxSize,
      sizeResolver: sizeResolver,
    );
    final held = isDragging.value || resizing.value;
    final showHandle = hovering.value || focused.value || held;

    final resizeCursor = axis == Axis.horizontal
        ? SystemMouseCursors.resizeColumn
        : SystemMouseCursors.resizeRow;

    // A double tap recognizer would hold back the focus of a single click.
    final lastClick = useRef<DateTime?>(null);
    void onClick() {
      focusNode.requestFocus();
      final previous = lastClick.value;
      final now = clock.now();
      final isDouble =
          previous != null && now.difference(previous) <= kDoubleTapTimeout;
      lastClick.value = isDouble ? null : now;
      if (isDouble) resize.to(normalSize);
    }

    void onStart(DragStartDetails details) {
      startSize.value = getSize();
      startPosition.value = details.globalPosition;
      isDragging.value = true;
      onDragStart?.call();
      ref.read(cursorControllerProvider.notifier).cursor(resizeCursor);
    }

    void onUpdate(DragUpdateDetails details) {
      final position = details.globalPosition;
      final delta = axis == Axis.horizontal
          ? position.dx - startPosition.value.dx
          : position.dy - startPosition.value.dy;

      resize.from(startSize.value, delta);
    }

    void onEnd() {
      startSize.value = 0.0;
      startPosition.value = Offset.zero;
      isDragging.value = false;
      onDragEnd?.call();
      ref.read(cursorControllerProvider.notifier).reset();
    }

    final barColor = held || focused.value
        ? context.colors.focusRing
        : Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.3);

    Widget buildBar(BoxConstraints constraints) {
      final extentMax = axis == Axis.horizontal
          ? constraints.maxHeight
          : constraints.maxWidth;
      final longest = min(extentMax * _extent.share, _extent.longest);
      final extent = held ? longest : longest / 2;

      final width = axis == Axis.horizontal ? _thickness : extent;
      final height = axis == Axis.horizontal ? extent : _thickness;

      return AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
        width: showHandle ? width : 0,
        height: showHandle ? height : 0,
        decoration: BoxDecoration(
          color: barColor,
          borderRadius: context.shapes.smallBorderRadius,
        ),
      );
    }

    final sizedBox = SizedBox(
      width: axis == Axis.horizontal ? hitThickness : null,
      height: axis == Axis.vertical ? hitThickness : null,
      child: Center(
        child: LayoutBuilder(
          builder: (context, constraints) => buildBar(constraints),
        ),
      ),
    );

    return ManagedActionSet(
      shortcuts: [
        // Enter and Space start or end keyboard resizing.
        ActionShortcut(
          command: ItemCommands.activate,
          label: "Resize",
          show: !resizing.value,
          priority: 0,
          onInvoke: (_) => resizing.value = !resizing.value,
        ),
        // Escape ends resizing; otherwise it stays with the panel.
        if (resizing.value) ...[
          ActionShortcut(
            command: NavigationCommands.dismiss,
            label: "Done",
            priority: 0,
            onInvoke: (_) => resizing.value = false,
          ),
          ActionShortcut.direction(
            command: FieldCommands.changeValue,
            label: "Change size",
            priority: 1,
            onDirection: (_, direction) => switch ((axis, direction)) {
              (Axis.horizontal, TraversalDirection.left) ||
              (
                Axis.vertical,
                TraversalDirection.up,
              ) => resize.by(-_keyboardStep),
              (Axis.horizontal, TraversalDirection.right) ||
              (
                Axis.vertical,
                TraversalDirection.down,
              ) => resize.by(_keyboardStep),
              _ => null,
            },
          ),
          ActionShortcut(
            command: SidePanelCommands.normalSize,
            show: getSize() != normalSize,
            priority: 0,
            onInvoke: (_) => resize.to(normalSize),
          ),
          if (minSize != null)
            ActionShortcut(
              command: FieldCommands.first,
              show: false,
              priority: 0,
              onInvoke: (_) => resize.toBound(DimensionResizeBound.minimum),
            ),
          if (maxSize != null)
            ActionShortcut(
              command: FieldCommands.last,
              show: false,
              priority: 0,
              onInvoke: (_) => resize.toBound(DimensionResizeBound.maximum),
            ),
        ],
      ],
      child: FocusableActionDetector(
        focusNode: focusNode,
        onShowFocusHighlight: (value) => focused.value = value,
        child: Semantics(
          label: semanticLabel,
          hint: resizing.value
              ? "Resizing. Arrows change the size, Escape ends"
              : "Press Enter to resize",
          value: getSize().round().toString(),
          increasedValue: resize
              .resolve(getSize(), _keyboardStep)
              .round()
              .toString(),
          decreasedValue: resize
              .resolve(getSize(), -_keyboardStep)
              .round()
              .toString(),
          onIncrease: () => resize.by(_keyboardStep),
          onDecrease: () => resize.by(-_keyboardStep),
          child: MouseRegion(
            cursor: resizeCursor,
            onEnter: (_) => hovering.value = true,
            onExit: (_) => hovering.value = false,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              dragStartBehavior: DragStartBehavior.down,
              onTap: onClick,
              onHorizontalDragStart: axis == Axis.horizontal ? onStart : null,
              onHorizontalDragUpdate: axis == Axis.horizontal ? onUpdate : null,
              onHorizontalDragEnd: axis == Axis.horizontal
                  ? (_) => onEnd()
                  : null,
              onHorizontalDragCancel: axis == Axis.horizontal ? onEnd : null,
              onVerticalDragStart: axis == Axis.vertical ? onStart : null,
              onVerticalDragUpdate: axis == Axis.vertical ? onUpdate : null,
              onVerticalDragEnd: axis == Axis.vertical ? (_) => onEnd() : null,
              onVerticalDragCancel: axis == Axis.vertical ? onEnd : null,
              child: sizedBox,
            ),
          ),
        ),
      ),
    );
  }
}

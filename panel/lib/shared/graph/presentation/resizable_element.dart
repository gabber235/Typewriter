import "package:typewriter_panel/typewriter_panel.dart";

/// Adds a corner resize handle and transient outline to a graph element.
///
/// Pointer dimensions are rounded to [cellSize] and clamped to one cell. The
/// callbacks receive preview values during the gesture and the final value on
/// completion. The parent owns persistence and may omit callbacks to disable
/// resizing.
class ResizableElement extends HookConsumerWidget {
  const ResizableElement({
    required this.element,
    required this.onResizeStart,
    required this.onResizeUpdate,
    required this.onResizeEnd,
    required this.child,
    required this.cellSize,
    this.onResizeCancel,
    super.key,
  });

  final GraphElement element;
  final GraphResizeCallback? onResizeStart;
  final GraphResizeCallback? onResizeUpdate;
  final GraphResizeCallback? onResizeEnd;
  final VoidCallback? onResizeCancel;
  final Widget child;
  final double cellSize;

  /// How large the corner is that resizes. All of it lies on the element, as
  /// new lines are drawn from outside of it.
  static const handleSize = 24.0;

  /// What assistive technology reads for the corner resize handle.
  static const resizeHandleLabel = "Resize";

  (int, int) _calculateNewSize(
    double deltaWidth,
    double deltaHeight,
    int originalWidth,
    int originalHeight,
  ) {
    final deltaCellWidth = (deltaWidth / cellSize).round();
    final deltaCellHeight = (deltaHeight / cellSize).round();
    return (
      max(originalWidth + deltaCellWidth, 1),
      max(originalHeight + deltaCellHeight, 1),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final animationController = useAnimationController(
      duration: 700.ms,
      reverseDuration: 250.ms,
    );
    final animation = useAnimation(
      CurvedAnimation(
        parent: animationController,
        curve: ElasticOutCurve(0.4),
        reverseCurve: Curves.fastLinearToSlowEaseIn,
      ),
    );
    final isHovering = useState(false);
    final startData = useState<(Offset, int, int)?>(null);

    /// The size the element takes with the handle at [position], or null
    /// when no resize is in progress.
    (int, int)? sizeAt(Offset position) {
      final start = startData.value;
      if (start == null) return null;
      final delta = position - start.$1;
      return _calculateNewSize(delta.dx, delta.dy, start.$2, start.$3);
    }

    void resetInteraction() {
      startData.value = null;
      ref.read(cursorControllerProvider.notifier).reset();
      if (!isHovering.value) animationController.reverse();
    }

    return ResizableElementSurface(
      handleSize: handleSize,
      animationProgress: animation,
      outlineColor: Theme.of(context).colorScheme.onSurface,
      gestureDetector: MouseRegion(
        onEnter: (_) {
          isHovering.value = true;
          if (startData.value != null) return;
          animationController.forward();
        },
        onExit: (_) {
          isHovering.value = false;
          if (startData.value != null) return;
          animationController.reverse();
        },
        cursor: startData.value != null
            ? SystemMouseCursors.grabbing
            : !kIsWeb && defaultTargetPlatform == TargetPlatform.macOS
            ? SystemMouseCursors.grab
            : SystemMouseCursors.resizeUpLeftDownRight,
        // A cancelled pointer ends the pan like a release, so the cancel is
        // caught before the pan recognizer sees it and the resize is dropped
        // instead of committed.
        child: Listener(
          onPointerCancel: (_) {
            if (startData.value == null) return;
            onResizeCancel?.call();
            resetInteraction();
          },
          child: GestureDetector(
            onPanStart: onResizeStart == null
                ? null
                : (details) {
                    ref
                        .read(cursorControllerProvider.notifier)
                        .cursor(SystemMouseCursors.grabbing);
                    animationController.forward();
                    startData.value = (
                      details.localPosition,
                      element.width,
                      element.height,
                    );
                    onResizeStart!(element.id, element.width, element.height);
                  },
            onPanUpdate: onResizeUpdate == null
                ? null
                : (details) {
                    final size = sizeAt(details.localPosition);
                    if (size == null) return;
                    onResizeUpdate!(element.id, size.$1, size.$2);
                  },
            onPanEnd: onResizeEnd == null
                ? null
                : (details) {
                    final size = sizeAt(details.localPosition);
                    if (size == null) return;
                    onResizeEnd!(element.id, size.$1, size.$2);
                    resetInteraction();
                  },
            child: Semantics(
              container: true,
              label: resizeHandleLabel,
              child: ColoredBox(
                color: Colors.transparent,
                child: SizedBox(width: handleSize, height: handleSize),
              ),
            ),
          ),
        ),
      ),
      child: child,
    );
  }
}

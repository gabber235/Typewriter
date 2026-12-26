import "package:typewriter_panel/typewriter_panel.dart";

/// Shows [builder] in a card that slides up from the bottom, which is how
/// small screens show what opens beside its button on a desktop.
///
/// The card is as high as its content needs and scrolls once it would cover
/// most of the screen. Dragging or tapping the handle, tapping outside and
/// going back all close it.
Future<T?> showPanelSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
}) {
  final container = ProviderScope.containerOf(context);
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    elevation: 0,
    builder: (context) => UncontrolledProviderScope(
      container: container,
      child: _PanelSheet(child: Builder(builder: builder)),
    ),
  );
}

class _PanelSheet extends StatelessWidget {
  const _PanelSheet({required this.child});

  static const _maxHeightShare = 0.8;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      // Stays above the on screen keyboard.
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        minimum: EdgeInsets.all(context.spacing.space3),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * _maxHeightShare,
          ),
          child: Surface(
            color: colors.surfaceRaised,
            foreground: colors.contentPrimary,
            secondaryForeground: colors.contentSecondary,
            child: Material(
              color: colors.surfaceRaised,
              borderRadius: context.shapes.largeBorderRadius,
              clipBehavior: Clip.antiAlias,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const _DragHandle(),
                  Flexible(child: child),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The line that shows the sheet can be dragged away.
class _DragHandle extends StatelessWidget {
  const _DragHandle();

  static const _size = Size(36, 4);

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: "Close",
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => Navigator.of(context).pop(),
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: context.spacing.space3),
        child: Center(
          heightFactor: 1,
          child: SizedBox.fromSize(
            size: _size,
            child: DecoratedBox(
              decoration: ShapeDecoration(
                color: context.colors.contentSecondary.withValues(alpha: .5),
                shape: const StadiumBorder(),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

import "package:flutter/physics.dart";
import "package:typewriter_panel/typewriter_panel.dart";

/// Shows [builder] in a sheet that slides up from the bottom, which is how
/// small screens show what opens beside its button on a desktop.
///
/// The sheet is as high as its content needs, and its content scrolls once it
/// would cover most of the screen. Sheet and content move as one: a finger that
/// pulls down a list from its top pulls the sheet along, and pushes it back
/// before the list scrolls again. Pulling it away, tapping the handle, tapping
/// outside and going back all close it.
Future<T?> showPanelSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
}) => Navigator.of(context).push(
  _SheetRoute<T>(
    builder: builder,
    container: ProviderScope.containerOf(context),
    themes: InheritedTheme.capture(
      from: context,
      to: Navigator.of(context).context,
    ),
    still: MediaQuery.disableAnimationsOf(context),
    barrierColor: context.colors.scrim.withValues(alpha: 0.5),
  ),
);

class _SheetRoute<T> extends PopupRoute<T> {
  _SheetRoute({
    required this.builder,
    required this.container,
    required this.themes,
    required this.still,
    required this.barrierColor,
  });

  final WidgetBuilder builder;
  final ProviderContainer container;
  final CapturedThemes themes;
  final bool still;

  @override
  final Color barrierColor;

  @override
  bool get barrierDismissible => true;

  @override
  String? get barrierLabel => "Dismiss";

  @override
  Duration get transitionDuration =>
      still ? Duration.zero : const Duration(milliseconds: 300);

  /// Goes on from wherever a finger left the sheet.
  @override
  Simulation? createSimulation({required bool forward}) => still
      ? null
      : SpringSimulation(
          SpringDescription.withDampingRatio(
            mass: 1,
            stiffness: forward ? 420 : 520,
          ),
          controller!.value,
          forward ? 1 : 0,
          0,
          tolerance: const Tolerance(distance: 0.002, velocity: 0.02),
          snapToEnd: true,
        );

  /// How far the sheet is up, which a finger moves as well.
  AnimationController get up => controller!;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => UncontrolledProviderScope(
    container: container,
    child: themes.wrap(
      _PanelSheet(
        route: this,
        child: Builder(builder: builder),
      ),
    ),
  );
}

/// Lets a finger move a sheet of [height], and sends it on when let go.
final class _SheetPull {
  _SheetPull(this.route, this.height);

  final _SheetRoute<Object?> route;
  final ValueGetter<double> height;

  /// Faster than this is a throw, whichever half of the way the sheet is.
  static const _thrown = 600.0;

  bool _pulled = false;

  /// Whether a finger moved the sheet from its place. On its way up or down by
  /// itself it is not.
  bool get pulled => _pulled;

  /// Moves the sheet down by [delta] and returns what it could not move.
  double pull(double delta) {
    if (!route.isCurrent) return 0;
    final wanted = route.up.value - delta / height();
    route.up.value = clampDouble(wanted, 0, 1);
    _pulled = route.up.value < 1;
    return wanted > 1 ? (1 - wanted) * height() : 0;
  }

  void letGo(double velocity) {
    if (!_pulled) return;
    _pulled = false;
    if (velocity > _thrown || velocity > -_thrown && route.up.value < 0.6) {
      route.navigator?.pop();
    } else {
      unawaited(route.up.animateTo(1, curve: Curves.easeOutCubic));
    }
  }
}

/// Scrolls a list in a sheet, and pulls the sheet once the list is at its top.
final class _SheetPhysics extends ClampingScrollPhysics {
  const _SheetPhysics(this.pull, {super.parent});

  final _SheetPull pull;

  @override
  _SheetPhysics applyTo(ScrollPhysics? ancestor) =>
      _SheetPhysics(pull, parent: buildParent(ancestor));

  @override
  double applyPhysicsToUserOffset(ScrollMetrics position, double offset) {
    if (position.axis != Axis.vertical) return offset;
    if (offset < 0) return pull.pulled ? pull.pull(offset) : offset;
    final room = position.pixels - position.minScrollExtent;
    if (offset <= room) return offset;
    pull.pull(offset - max(0, room));
    return max(0, room);
  }

  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) {
    if (position.axis != Axis.vertical || !pull.pulled) {
      return super.createBallisticSimulation(position, velocity);
    }
    pull.letGo(-velocity);
    return null;
  }
}

class _SheetScrolling extends MaterialScrollBehavior {
  const _SheetScrolling(this.pull);

  final _SheetPull pull;

  @override
  Set<PointerDeviceKind> get dragDevices => PointerDeviceKind.values.toSet();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) => _SheetPhysics(pull);

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) => child;

  @override
  bool shouldNotify(_SheetScrolling oldDelegate) => oldDelegate.pull != pull;
}

class _PanelSheet extends HookWidget {
  const _PanelSheet({required this.route, required this.child});

  static const _maxHeightShare = 0.8;
  static const _widest = 640.0;

  final _SheetRoute<Object?> route;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final sheet = useMemoized(GlobalKey.new);
    final pull = useMemoized(
      () => _SheetPull(route, () => sheet.currentContext?.size?.height ?? 1),
    );
    return Padding(
      // Stays above the on screen keyboard.
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Align(
        alignment: Alignment.bottomCenter,
        child: ConstrainedBox(
          key: sheet,
          constraints: BoxConstraints(
            maxWidth: _widest,
            maxHeight: MediaQuery.sizeOf(context).height * _maxHeightShare,
          ),
          child: SlideTransition(
            position: Tween(
              begin: const Offset(0, 1),
              end: Offset.zero,
            ).animate(route.up),
            child: Surface(
              color: colors.surfaceRaised,
              foreground: colors.contentPrimary,
              secondaryForeground: colors.contentSecondary,
              child: Material(
                color: colors.surfaceRaised,
                borderRadius: BorderRadius.only(
                  topLeft: context.shapes.largeRadius,
                  topRight: context.shapes.largeRadius,
                ),
                clipBehavior: Clip.antiAlias,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  excludeFromSemantics: true,
                  onVerticalDragUpdate: (drag) => pull.pull(drag.delta.dy),
                  onVerticalDragEnd: (drag) =>
                      pull.letGo(drag.primaryVelocity ?? 0),
                  onVerticalDragCancel: () => pull.letGo(0),
                  child: SafeArea(
                    top: false,
                    minimum: EdgeInsets.only(bottom: context.spacing.space2),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const _DragHandle(),
                        Flexible(
                          child: ScrollConfiguration(
                            behavior: _SheetScrolling(pull),
                            child: child,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The line that shows the sheet can be pulled away.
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

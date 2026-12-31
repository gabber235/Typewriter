import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// The ground a resource lies on: its accent, and its icon once more large and
/// faint. [child] lies on it in the middle, away from its edges, and nothing of
/// it comes outside the [outline].
///
/// Every card has this one, whoever says what lies on it. What is on it finds
/// its sizes in the [ResourceRoom].
class ResourceGround extends StatelessWidget {
  const ResourceGround({
    required this.appearance,
    required this.outline,
    required this.child,
    super.key,
  });

  final skir.ResourceAppearance appearance;
  final PresentationOutline outline;
  final Widget child;

  /// The height it has where its place gives it none, as in a list.
  static const _height = 50.0;

  @override
  Widget build(BuildContext context) {
    final look = AccentGround.of(context, appearance.accentColor);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 140),
      curve: Curves.easeOut,
      clipBehavior: Clip.antiAlias,
      decoration: ShapeDecoration(color: look.ground, shape: outline),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = Size(
            constraints.maxWidth,
            constraints.hasBoundedHeight ? constraints.maxHeight : _height,
          );
          final room = ResourceRoom(
            size: size,
            pointed: outline.pointedOn(size),
            ink: look.content,
            softInk: look.contentSecondary,
            child: child,
          );
          final content = Padding(
            padding: room.insets,
            child: Align(
              alignment: room.isTall
                  ? AlignmentDirectional.topStart
                  : AlignmentDirectional.centerStart,
              child: room,
            ),
          );
          return SizedBox(
            height: size.height,
            child: room.isNarrow || !size.isFinite
                ? content
                : Stack(
                    fit: StackFit.expand,
                    children: [
                      _Ghost(
                        icon: appearance.icon,
                        color: look.ghost,
                        room: room,
                      ),
                      content,
                    ],
                  ),
          );
        },
      ),
    );
  }
}

/// How much room what lies on a [ResourceGround] has, and with that how large
/// it is there. It is the same for every card, so they look alike side by side.
class ResourceRoom extends InheritedWidget {
  const ResourceRoom({
    required this.size,
    required this.ink,
    required this.softInk,
    required super.child,
    this.pointed = 0,
    super.key,
  });

  /// All of the ground, with what lies free around its content.
  final Size size;

  /// How much of its end narrows to a point.
  final double pointed;

  /// The color of what is said first, and of what is said after it.
  final Color ink;
  final Color softInk;

  static ResourceRoom? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType();

  /// The height from which there is room for more than a name and a summary.
  static const roomy = 84.0;

  /// What lies between the mark and the words beside it.
  static const gap = 12.5;

  bool get isTall => size.height >= roomy;

  /// A low row keeps the name and gives up the room around it.
  bool get isLow => size.height < 40;

  /// There is only room for the mark.
  bool get isNarrow => size.width < 96;

  /// Where what stands beside each other has its place.
  CrossAxisAlignment get beside =>
      isTall ? CrossAxisAlignment.start : CrossAxisAlignment.center;

  double get mark =>
      max(0, min(size.shortestSide - (isLow ? 6 : 16), isTall ? 32 : 25));

  double get titleSize => isTall
      ? 15
      : isLow
      ? 12
      : 13;

  double get detailSize => isTall ? 13 : 12;

  EdgeInsetsDirectional get insets {
    final (top, bottom) = isTall
        ? (10.0, 10.0)
        : isLow
        ? (1.0, 1.0)
        : (6.0, 5.0);
    final side = (size.width - mark) / 2;
    return isNarrow
        ? EdgeInsetsDirectional.fromSTEB(side, top, side, bottom)
        : EdgeInsetsDirectional.fromSTEB(gap, top, 10 + pointed * 0.43, bottom);
  }

  @override
  bool updateShouldNotify(ResourceRoom old) =>
      size != old.size ||
      pointed != old.pointed ||
      ink != old.ink ||
      softInk != old.softInk;
}

/// The icon of a card once more, large and faint, cut off by its edge. Where the
/// end is pointed it lies before the point, and smaller: the slants would cut so
/// much of it that nobody could tell what it is.
class _Ghost extends StatelessWidget {
  const _Ghost({required this.icon, required this.color, required this.room});

  final skir.Icon icon;
  final Color color;
  final ResourceRoom room;

  @override
  Widget build(BuildContext context) {
    final ResourceRoom(:pointed, size: Size(:height)) = room;
    final size = min(height * (pointed > 0 ? 1.15 : 1.5), 150.0);
    return Positioned(
      right: pointed > 0 ? pointed : size * -0.1,
      bottom: pointed > 0 ? min(0, (height - size) / 2) : size * -0.2,
      width: size,
      height: size,
      child: Transform.rotate(
        angle: -0.2,
        child: ResourceIcon(
          icon: icon,
          color: color,
          size: size,
          standIn: const SizedBox.shrink(),
        ),
      ),
    );
  }
}

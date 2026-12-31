import "package:typewriter_panel/typewriter_panel.dart";

/// The main thing to do on a page, floating at the bottom right of a [Stack].
///
/// It comes in with the page, and lists keep what has the keyboard out from
/// under it.
class PageAction extends StatelessWidget {
  const PageAction({required this.child, super.key});

  final Widget child;

  /// What a list leaves free after its last row, so that the row can be read
  /// beside the action.
  static const roomBelow = 96.0;

  @override
  Widget build(BuildContext context) {
    final room = PageRoom.of(context);
    return Positioned(
      right: context.spacing.space4 + room.right,
      bottom: context.spacing.space4 + room.bottom,
      child: StaysAbove(
        child: StepsAside(
          child: FloatsOver(child: Rises(child: child)),
        ),
      ),
    );
  }
}

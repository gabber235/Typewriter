import "package:typewriter_panel/typewriter_panel.dart";

/// Builds by the part of its room that [of] picks, and only again when that
/// part changes.
///
/// A [LayoutBuilder] builds what is below it on every change of its room, such
/// as on each frame of a pane that slides open beside it. What only needs the
/// height, or whether something fits, does not have to.
class RoomBuilder<T> extends StatefulWidget {
  const RoomBuilder({required this.of, required this.builder, super.key});

  final T Function(BoxConstraints constraints) of;
  final Widget Function(BuildContext context, T room) builder;

  @override
  State<RoomBuilder<T>> createState() => _RoomBuilderState<T>();
}

class _RoomBuilderState<T> extends State<RoomBuilder<T>> {
  ({T room, Widget child})? _built;

  @override
  void didUpdateWidget(RoomBuilder<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    _built = null;
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final room = widget.of(constraints);
      if (_built case (room: final before, :final child) when before == room) {
        return child;
      }
      // What it follows through its context builds only this part again.
      final child = Builder(
        builder: (context) => widget.builder(context, room),
      );
      _built = (room: room, child: child);
      return child;
    },
  );
}

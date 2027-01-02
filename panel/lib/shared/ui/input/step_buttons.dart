import "package:typewriter_panel/typewriter_panel.dart";

/// Makes the value of a field a step less or more, such as a number, a duration
/// or a chance.
///
/// In a [SteppedField] they show once a person turns to it, so a page full of
/// numbers stays calm and every value has the whole field. The keyboard has the
/// arrows up and down instead, so a field stays one stop.
class StepButtons extends StatelessWidget {
  const StepButtons({
    required this.onLess,
    required this.onMore,
    this.less = "Decrease",
    this.more = "Increase",
    super.key,
  });

  /// Null when it cannot be any less.
  final VoidCallback? onLess;

  /// Null when it cannot be any more.
  final VoidCallback? onMore;
  final String less;
  final String more;

  /// How much wider a field is with these in it.
  static double get width => 2 * (usesTouch ? 44 : ButtonSize.small.height);

  @override
  Widget build(BuildContext context) {
    // Nobody may change it, so there is nothing to press.
    if (onLess == null && onMore == null) return const SizedBox.shrink();
    if (_StepRoom.isNarrow(context)) return const SizedBox.shrink();
    return Revealed.makingRoom(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Button.icon(
            label: less,
            size: ButtonSize.small,
            icon: const Icon(Icons.remove_rounded),
            onPressed: onLess,
          ),
          Button.icon(
            label: more,
            size: ButtonSize.small,
            icon: const Icon(Icons.add_rounded),
            onPressed: onMore,
          ),
        ],
      ),
    );
  }
}

/// A field whose value has [StepButtons]. Where it is too narrow for them, such
/// as one of four numbers in a row, it leaves them out: the number always shows.
/// A person types there, uses the arrows, or drags what stands before the value.
class SteppedField extends StatelessWidget {
  const SteppedField({required this.child, super.key});

  final Widget child;

  /// What a value needs beside the buttons to be read.
  static const _value = 64.0;

  @override
  Widget build(BuildContext context) => RevealScope(
    child: RoomBuilder(
      of: (constraints) => constraints.maxWidth < _value + StepButtons.width,
      builder: (context, narrow) => _StepRoom(narrow: narrow, child: child),
    ),
  );
}

class _StepRoom extends InheritedWidget {
  const _StepRoom({required this.narrow, required super.child});

  final bool narrow;

  static bool isNarrow(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_StepRoom>()?.narrow ?? false;

  @override
  bool updateShouldNotify(_StepRoom old) => narrow != old.narrow;
}

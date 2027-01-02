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
    if (_StepRoom.isNarrow(context)) {
      // Too small for a finger. A person types there, or drags what stands
      // before the value.
      if (usesTouch) return const SizedBox.shrink();
      return Revealed.makingRoom(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _SmallStep(
              label: more,
              icon: Icons.keyboard_arrow_up_rounded,
              onPressed: onMore,
            ),
            _SmallStep(
              label: less,
              icon: Icons.keyboard_arrow_down_rounded,
              onPressed: onLess,
            ),
          ],
        ),
      );
    }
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

/// A field whose value has [StepButtons]. Where it is too narrow for both beside
/// each other, such as one of three coordinates, they stand above each other.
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

class _SmallStep extends StatelessWidget {
  const _SmallStep({
    required this.label,
    required this.icon,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    button: true,
    enabled: onPressed != null,
    label: label,
    onTap: onPressed,
    child: ControlDetector(
      // The keyboard types the value, so it has nothing to do here.
      highlighted: false,
      onPressed: onPressed,
      builder: (context, touch) => SizedBox(
        width: 22,
        height: context.spacing.space4,
        child: Icon(
          icon,
          size: 16,
          color: Color.lerp(
            context.colors.contentSecondary,
            context.colors.contentPrimary,
            touch.reach.clamp(0, 1),
          ),
        ),
      ),
    ),
  );
}

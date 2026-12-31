import "package:typewriter_panel/typewriter_panel.dart";

/// One thing a person can pick, whichever control offers it.
@immutable
final class Choice<T> {
  const Choice({
    required this.value,
    required this.label,
    this.icon,
    this.color,
    this.detail,
    this.content,
    this.enabled = true,
    this.note,
  });

  final T value;

  /// Its name. Searching looks here, and so does a screen reader.
  final String label;
  final Widget? icon;

  /// Its own color, for a choice that people know by one. It colors the choice
  /// once picked, and its icon in a list.
  final Color? color;

  /// Tells more about it at the end of its row in a list.
  final Widget? detail;

  /// Draws it instead of [label], for a choice that looks like what it stands
  /// for.
  final Widget? content;
  final bool enabled;

  /// Says what picking it means, or why it cannot be picked.
  final String? note;

  /// What stands in front of its name in a list: its icon in its own color, or
  /// a dot when it only has a color.
  Widget? get mark => switch ((icon, color)) {
    (final icon?, final color?) => IconTheme.merge(
      data: IconThemeData(color: color),
      child: icon,
    ),
    (null, final color?) => ColorDot(color),
    (final icon, _) => icon,
  };
}

/// Stands for something that people know by its color.
class ColorDot extends StatelessWidget {
  const ColorDot(this.color, {super.key});

  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 10,
    child: DecoratedBox(
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    ),
  );
}

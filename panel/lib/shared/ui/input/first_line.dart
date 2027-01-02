import "package:typewriter_panel/typewriter_panel.dart";

/// Stands [child] in the middle of the first line of a field beside or in it,
/// however many lines the field has.
class FirstLine extends StatelessWidget {
  const FirstLine({
    required this.child,
    this.text,
    this.inset,
    this.least = 0,
    super.key,
  }) : _fills = false;

  /// The field itself, whose text stands in the middle while it has one line.
  const FirstLine.field({
    required this.child,
    this.text,
    this.inset,
    this.least = 0,
    super.key,
  }) : _fills = true;

  final Widget child;

  /// How the field writes, where it is not the usual way.
  final TextStyle? text;

  /// The room above the first line of the field, and below it.
  final double? inset;

  /// How high the first line is at least, where something beside it is higher
  /// than the text.
  final double least;
  final bool _fills;

  @override
  Widget build(BuildContext context) {
    final text = context.theme.textTheme.bodyMedium!.merge(this.text);
    final line = MediaQuery.textScalerOf(context)
        .scale(text.fontSize! * (text.height ?? 1.4));
    return ConstrainedBox(
      constraints: BoxConstraints(
        minHeight: max(least, line + 2 * (inset ?? context.spacing.space2)),
      ),
      child: Align(
        alignment: _fills ? AlignmentDirectional.centerStart : Alignment.center,
        widthFactor: _fills ? null : 1,
        heightFactor: 1,
        child: child,
      ),
    );
  }
}

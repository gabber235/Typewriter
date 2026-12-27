import "package:typewriter_panel/typewriter_panel.dart";

part "field_look.freezed.dart";

/// Everything around what a person types: the words, what stands beside the
/// text and, where a creator asks for it, another shape.
///
/// Every field takes the same look, whether it holds text, a number, a color, a
/// date or a choice.
@freezed
abstract class FieldLook with _$FieldLook {
  const factory FieldLook({
    /// Shown while the field is empty.
    String? hint,

    /// Shown below the field. An error or warning takes its place.
    String? help,
    String? error,
    String? warning,

    /// Usually an icon, before the value.
    Widget? leading,

    /// Stands after the value, such as a [FieldUnit] or a small button.
    @Default([]) List<Widget> trailing,

    /// Shows at the field while a person points at it or is in it. It can hold
    /// anything worth knowing before the value changes, such as
    /// [DifferingValues].
    Widget? card,
    @Default(FieldShape()) FieldShape shape,
  }) = _FieldLook;
  const FieldLook._();

  /// The opaque color behind the text at [context].
  Color fillOf(BuildContext context) => shape.bare
      ? Surface.colorOf(context)
      : WellColors.of(context, fill: shape.fill).fill;

  /// The look of a field whose selected owners hold different values.
  FieldLook get forMixedValue => copyWith(
    hint: hint ?? "Multiple values",
    help: help ?? mixedValueReplacementMessage,
  );
}

/// How a field is drawn. Only what a creator chose, or a field inside a surface
/// of its own, differs from the rest of the panel.
@freezed
abstract class FieldShape with _$FieldShape {
  const factory FieldShape({
    /// Leaves out the well, for a field inside a surface of its own.
    @Default(false) bool bare,

    /// Takes less room.
    @Default(false) bool compact,

    /// The space around the text.
    EdgeInsetsGeometry? padding,
    Color? fill,
    BorderSide? side,
    BorderRadius? radius,
    TextStyle? text,
    TextStyle? hint,
    @Default(TextAlign.start) TextAlign align,
  }) = _FieldShape;
}

/// What the value of a field is counted in, such as "seconds".
class FieldUnit extends StatelessWidget {
  const FieldUnit(this.unit, {super.key});

  final String unit;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: 7),
    child: Text(
      unit,
      style: Theme.of(context).textTheme.bodyMedium!
          .copyWith(color: context.colors.contentSecondary),
    ),
  );
}

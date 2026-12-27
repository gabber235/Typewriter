import "package:typewriter_panel/typewriter_panel.dart";

part "field_look.freezed.dart";

/// Everything around what a person types: the words, the icons and, where a
/// creator asks for it, another shape.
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

    /// Usually a small button, after the value.
    Widget? trailing,

    /// What each of the selected things holds, for a field that stands for
    /// several of them with different values.
    @Default([]) List<({String owner, String? value})> differing,

    /// What the value is counted in, such as "seconds".
    String? unit,

    /// Leaves out the well, for a field inside a surface of its own.
    @Default(false) bool bare,

    /// Takes less room.
    @Default(false) bool compact,

    /// The space around the text.
    EdgeInsetsGeometry? padding,
    Color? fill,
    BorderSide? side,
    BorderRadius? radius,
    TextStyle? hintStyle,
  }) = _FieldLook;
  const FieldLook._();

  /// The opaque color behind the text at [context].
  Color fillOf(BuildContext context) =>
      bare ? Surface.colorOf(context) : WellColors.of(context, fill: fill).fill;

  /// The look of a field whose selected owners hold different values.
  FieldLook get forMixedValue => copyWith(
    hint: hint ?? "Multiple values",
    help: help ?? mixedValueReplacementMessage,
  );
}

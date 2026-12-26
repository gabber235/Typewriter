import "package:typewriter_panel/typewriter_panel.dart";

const mixedValueReplacementMessage =
    "Changing this replaces all selected values.";

extension MixedValueInputDecoration on InputDecoration {
  InputDecoration get forMixedValue => copyWith(
    hintText: hintText ?? "Multiple values",
    helperText: helperText ?? mixedValueReplacementMessage,
  );
}

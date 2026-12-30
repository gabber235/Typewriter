import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "override_target.freezed.dart";

/// What an override changes: one part of its variable, for some of its keys.
@freezed
abstract class OverrideTarget with _$OverrideTarget {
  const factory OverrideTarget({
    /// The fields the variable keeps apart by what the override remembers them
    /// by, or null while it holds one value.
    required Map<String, String>? fields,

    /// The field the override changes, or empty when it names none.
    required String field,

    /// The keys of the variable, each with the line that says who it is. One
    /// without a line can be anyone. Which use of its book the variable is of
    /// comes first, unless the override is in that book itself.
    required List<LinkInput> keys,
  }) = _OverrideTarget;
}

extension OverrideTargets on AuthoringDocument {
  /// What the override stored as [entry] changes, or null while it names no
  /// variable.
  OverrideTarget? overrideTargetOf(skir.ResourceId entry) {
    final record = resource(entry);
    final target = record?.authoredField("variable")?.authoredLink?.target;
    final variable = target == null ? null : resource(target.resource);
    if (record == null || target == null || variable == null) return null;
    final fields = variable
        .authoredField("holds")
        ?.authoredField("fields")
        ?.authoredItems;
    return OverrideTarget(
      fields: fields == null
          ? null
          : {
              for (final field in fields)
                field.id.value:
                    field.value.authoredField("name")?.authoredString ?? "",
            },
      field: record.authoredField("field")?.authoredString ?? "",
      keys: filledInputs([
        ?useAsKey(target.resource, from: entry),
        ...declaredInputs(variable.authoredField("keys")),
      ], record.authoredField("keys")),
    );
  }
}

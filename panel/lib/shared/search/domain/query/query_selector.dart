import "package:typewriter_panel/typewriter_panel.dart";

part "query_selector.freezed.dart";

const quotes = ["'", '"'];

/// Whether a selector may occur once or repeatedly in one query.
enum QueryMultiplicity { single, multiple }

/// Grammar and validation policy for one selector.
///
/// Definitions are merged by selector ID when sources contribute additional
/// selector capabilities. The merged definition is the parser authority used
/// by both query execution and suggestions.
sealed class QuerySelectorDefinition {
  const QuerySelectorDefinition({
    required this.id,
    this.caseSensitive = false,
    this.multiplicity = QueryMultiplicity.multiple,
    this.color,
  });

  final String id;
  final bool caseSensitive;
  final QueryMultiplicity multiplicity;
  final Color? color;

  /// Combines compatible definitions with the same selector ID.
  QuerySelectorDefinition merge(QuerySelectorDefinition other);
}

/// Selector represented as a key with an optional value.
final class KeyValueSelectorDefinition extends QuerySelectorDefinition {
  const KeyValueSelectorDefinition({
    required super.id,
    required this.key,
    super.caseSensitive,
    super.multiplicity,
    super.color,
    this.value = const QuerySelectorValue.freeText(),
    this.description,
    this.name,
    this.icon,
  });
  final String key;

  /// The word a person knows it by, instead of the one in [key].
  final String? name;
  final IconValue? icon;

  /// What the selector narrows a search by, for a person choosing one.
  final String? description;
  final QuerySelectorValue value;

  /// The word in [key], such as `book` of `book:`; empty for a lone sign.
  String get word => RegExp(r"^\w+").stringMatch(key) ?? "";

  /// What to call it on screen.
  String get label {
    final name = this.name ?? (word.isEmpty ? key : word);
    return "${name[0].toUpperCase()}${name.substring(1)}";
  }

  @override
  QuerySelectorDefinition merge(QuerySelectorDefinition other) {
    if (other is! KeyValueSelectorDefinition ||
        id != other.id ||
        key != other.key ||
        caseSensitive != other.caseSensitive ||
        multiplicity != other.multiplicity ||
        value.runtimeType != other.value.runtimeType) {
      throw StateError("Conflicting definitions for selector $id");
    }
    return KeyValueSelectorDefinition(
      id: id,
      key: key,
      caseSensitive: caseSensitive,
      multiplicity: multiplicity,
      color: color,
      value: value.merge(other.value),
      description: description ?? other.description,
      name: name ?? other.name,
      icon: icon ?? other.icon,
    );
  }
}

extension QuerySelectorDefinitionsX on List<QuerySelectorDefinition> {
  /// Merges definitions by ID while preserving the first list's ordering.
  List<QuerySelectorDefinition> merge(List<QuerySelectorDefinition> other) {
    final result = <QuerySelectorDefinition>[];
    final otherById = {for (final s in other) s.id: s};
    for (final s in this) {
      final otherS = otherById.remove(s.id);
      if (otherS == null) {
        result.add(s);
        continue;
      }
      result.add(s.merge(otherS));
    }
    for (final s in otherById.values) {
      result.add(s);
    }
    return result;
  }
}

@freezed
/// Validation and suggestion policy for a selector value.
sealed class QuerySelectorValue with _$QuerySelectorValue {
  const factory QuerySelectorValue.freeText() = FreeTextSelectorValue;

  const factory QuerySelectorValue.enumValue(List<String> possibleValues) =
      EnumSelectorValue;

  const factory QuerySelectorValue.sourceBacked() = SourceBackedSelectorValue;

  const QuerySelectorValue._();

  /// Returns candidate values. Free text deliberately has no candidates.
  List<String> suggestions(String partial) => switch (this) {
    FreeTextSelectorValue() => const [],
    EnumSelectorValue(:final possibleValues) => possibleValues,
    SourceBackedSelectorValue() => const [],
  };

  /// Combines matching policies, unioning enum candidates. Incompatible policy
  /// kinds fail instead of widening validation to free text.
  QuerySelectorValue merge(QuerySelectorValue other) {
    return switch ((this, other)) {
      (FreeTextSelectorValue(), FreeTextSelectorValue()) => this,
      (SourceBackedSelectorValue(), SourceBackedSelectorValue()) => this,
      (
        EnumSelectorValue(possibleValues: final values),
        EnumSelectorValue(possibleValues: final otherValues),
      ) =>
        QuerySelectorValue.enumValue({...values, ...otherValues}.toList()),
      _ => throw StateError("Cannot merge incompatible selector values"),
    };
  }
}

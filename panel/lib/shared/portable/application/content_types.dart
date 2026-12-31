import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "content_types.freezed.dart";

/// What the types mean that the content of resources decides, as the Realm
/// said it. The panel never works one out itself.
@freezed
abstract class ContentTypes with _$ContentTypes {
  const factory ContentTypes({
    @Default(<skir.TypeDefinitionId, skir.ContentTypeMeaning>{})
    Map<skir.TypeDefinitionId, skir.ContentTypeMeaning> meanings,

    /// Whether an answer takes long enough to say so where nothing is known.
    @Default(false) bool late,
  }) = _ContentTypes;

  const ContentTypes._();

  /// The declaration of [id], or null for a type that is another one or that
  /// nothing decides.
  skir.PublishedType? declared(skir.TypeDefinitionId id) =>
      switch (meanings[id]) {
        skir.ContentTypeMeaning_declaredWrapper(:final value) => value,
        _ => null,
      };

  /// What [use] is once its own name is followed. Its arguments keep the names
  /// they have, so a value made with them follows a later change too.
  skir.TypeUse follow(skir.TypeUse use) => switch (use) {
    skir.TypeUse_namedWrapper(:final value) =>
      switch (meanings[value.definition]) {
        skir.ContentTypeMeaning_sameAsWrapper(:final value) => value,
        _ => use,
      },
    skir.TypeUse_nullableWrapper(:final value) => switch (follow(value.value)) {
      final skir.TypeUse_nullableWrapper followed => followed,
      final followed when followed == value.value => use,
      final followed => skir.TypeUse.createNullable(value: followed),
    },
    _ => use,
  };

  /// Why nobody can tell yet what [use] or one of its arguments is, or null
  /// when all of it is known.
  UndecidedType? undecided(skir.TypeUse use) => switch (use) {
    skir.TypeUse_namedWrapper(:final value) =>
      _undecidedNamed(value.definition) ??
          value.arguments.map(undecided).nonNulls.firstOrNull,
    skir.TypeUse_nullableWrapper(:final value) => undecided(value.value),
    skir.TypeUse_functionWrapper(:final value) =>
      value.parts.map(undecided).nonNulls.firstOrNull,
    _ => null,
  };

  UndecidedType? _undecidedNamed(skir.TypeDefinitionId id) {
    if (id.typeId is! skir.TypeId_contentWrapper) return null;
    return switch (meanings[id]) {
      skir.ContentTypeMeaning_declaredWrapper() => null,
      skir.ContentTypeMeaning_sameAsWrapper(:final value) => undecided(value),
      skir.ContentTypeMeaning_waitsForWrapper(:final value) =>
        UndecidedType.waitsFor(value),
      skir.ContentTypeMeaning_unavailableWrapper(:final value) =>
        UndecidedType.unavailable(value.message, value.at),
      _ => UndecidedType.asking(late: late),
    };
  }
}

/// Why it is not known what a type is.
@freezed
sealed class UndecidedType with _$UndecidedType {
  /// The value at [location] has to be filled in first.
  const factory UndecidedType.waitsFor(skir.ValueLocation location) =
      TypeWaitsFor;

  /// Nothing decides it, for the reason [message] gives about [at].
  const factory UndecidedType.unavailable(String message, skir.ResourceId at) =
      TypeUnavailable;

  /// The Realm has not said it yet, which is [late] when it takes long.
  const factory UndecidedType.asking({required bool late}) = TypeAsked;
}

extension NamedContentTypes on skir.TypeUse {
  /// Whether this names a type that the content of a resource decides.
  bool get namesContent => switch (this) {
    skir.TypeUse_namedWrapper(:final value) => value.namesContent,
    skir.TypeUse_nullableWrapper(:final value) => value.value.namesContent,
    skir.TypeUse_functionWrapper(:final value) => value.parts.any(
      (it) => it.namesContent,
    ),
    _ => false,
  };
}

extension NamedUseContentTypes on skir.NamedTypeUse {
  bool get namesContent =>
      definition.typeId is skir.TypeId_contentWrapper ||
      arguments.any((it) => it.namesContent);
}

extension HeldContentTypes on skir.DataValue {
  /// Whether a value in this one is of a type that content decides.
  bool get namesContentTypes => switch (this) {
    skir.DataValue_namedWrapper(:final value) =>
      value.actualType.namesContent || value.payload.namesContentTypes,
    skir.DataValue_recordWrapper(:final value) => value.fields.any(
      (it) => it.value.namesContentTypes,
    ),
    skir.DataValue_listValueWrapper(:final value) => value.items.any(
      (it) => it.value.namesContentTypes,
    ),
    skir.DataValue_setValueWrapper(:final value) => value.items.any(
      (it) => it.value.namesContentTypes,
    ),
    skir.DataValue_mapValueWrapper(:final value) => value.rows.any(
      (it) => it.key.namesContentTypes || it.value.namesContentTypes,
    ),
    _ => false,
  };
}

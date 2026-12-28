part of "../portable_presentation_renderer.dart";

/// What a folded item says about itself, so a person finds the right one
/// without opening them all.
extension PortableItemSummary on PortablePresentationScope {
  /// The first words that tell [value] apart: its name when it has one, else
  /// its first few values. Null when nothing is filled in yet.
  String? summaryOf(skir.DataValue value) {
    final words = _wordsOf(value, inside: false);
    return words == null || words.isEmpty ? null : words;
  }

  String? _wordsOf(skir.DataValue value, {required bool inside}) {
    if (value == skir.DataValue.unfilled || value == skir.DataValue.null_) {
      return null;
    }
    if (value.enumCaseName case final name?) return name.sentenceCase();
    if (value case skir.DataValue_namedWrapper(value: final named)) {
      final words = _wordsOf(named.payload, inside: inside);
      final definition = named.actualType.definition;
      if (named.payload is! skir.DataValue_recordWrapper ||
          !_isOneOfSeveralKinds(named.actualType)) {
        return words;
      }
      final kind = catalog?.typeDefinitionName(definition).sentenceCase();
      return words == null ? kind : "$kind: $words";
    }
    return switch (value) {
      skir.DataValue_stringValueWrapper(:final value) =>
        value.trim().split("\n").first.nullIfEmpty,
      // On its own a yes or no says nothing.
      skir.DataValue_booleanWrapper(:final value) =>
        inside ? null : (value ? "Yes" : "No"),
      skir.DataValue_linkWrapper(:final value) =>
        _appearanceOf(value.target.resource)?.label ?? "Removed",
      skir.DataValue_recordWrapper(:final value) => _wordsOfRecord(
        value.fields.toList(),
      ),
      skir.DataValue_listValueWrapper(:final value) => _wordsOfAll(
        value.items.map((item) => item.value),
      ),
      skir.DataValue_setValueWrapper(:final value) => _wordsOfAll(
        value.items.map((item) => item.value),
      ),
      skir.DataValue_integerWrapper() ||
      skir.DataValue_floatWrapper() ||
      skir.DataValue_decimalWrapper() ||
      skir.DataValue_timestampWrapper() ||
      skir.DataValue_durationWrapper() => portableExpressionDisplayText(value),
      _ => null,
    };
  }

  String? _wordsOfRecord(List<skir.FieldValue> fields) {
    final names = fields.where(
      (field) => const {"name", "title", "label"}.contains(field.name),
    );
    for (final field in names) {
      if (_wordsOf(field.value, inside: true) case final name?) return name;
    }
    return _wordsOfAll(fields.map((field) => field.value));
  }

  String? _wordsOfAll(Iterable<skir.DataValue> values) {
    final words = values
        .map((value) => _wordsOf(value, inside: true))
        .nonNulls
        .where((words) => words.isNotEmpty)
        .take(3);
    return words.isEmpty ? null : words.join(", ");
  }

  /// Whether a value of [type] could also have been of another kind, so its
  /// kind is worth saying.
  bool _isOneOfSeveralKinds(skir.NamedTypeUse type) =>
      catalog
          ?.published(type.definition)
          ?.ancestorTemplates
          .any((ancestor) => catalog!.hasKinds(ancestor.definition)) ??
      false;
}

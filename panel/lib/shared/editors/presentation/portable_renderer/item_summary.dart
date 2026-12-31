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
    if (value case skir.DataValue_namedWrapper(value: final named)) {
      if (named.payload == skir.DataValue.unit) {
        final name =
            kindNameOf(named.actualType.definition) ?? value.enumCaseName;
        return name?.sentenceCase();
      }
      if (_leadsOf(value) case final leads?) return leads;
      final words = _wordsOf(named.payload, inside: inside);
      final definition = named.actualType.definition;
      if (value.colorOf(null) case final color?) {
        return color.formatHex(includeAlpha: false);
      }
      final kind = named.payload is skir.DataValue_recordWrapper
          ? kindNameOf(definition)?.sentenceCase()
          : null;
      if (kind == null) return words;
      return words == null ? kind : "$kind: $words";
    }
    return switch (value) {
      skir.DataValue_stringValueWrapper(:final value) =>
        value.trim().split("\n").first.withoutMarkup.plainKey.nullIfEmpty,
      // On its own a yes or no says nothing.
      skir.DataValue_booleanWrapper(:final value) =>
        inside ? null : (value ? "Yes" : "No"),
      skir.DataValue_linkWrapper(:final value) =>
        _appearanceOf(value.target.resource)?.name ?? "Removed",
      skir.DataValue_recordWrapper(:final value) => _wordsOfRecord(
        value.fields.toList(),
      ),
      skir.DataValue_listValueWrapper(:final value) => _wordsOfAll(
        value.items.map((item) => item.value),
      ),
      skir.DataValue_setValueWrapper(:final value) => _wordsOfAll(
        value.items.map((item) => item.value),
      ),
      skir.DataValue_mapValueWrapper(:final value) => _wordsOfAll(
        value.rows.map((row) => row.key),
      ),
      skir.DataValue_integerWrapper() ||
      skir.DataValue_floatWrapper() ||
      skir.DataValue_decimalWrapper() ||
      skir.DataValue_timestampWrapper() ||
      skir.DataValue_durationWrapper() => portableExpressionDisplayText(value),
      _ => null,
    };
  }

  /// Where [link] leads when it is one of a chain. What it fills in there is a
  /// detail, which would only hide the target.
  String? _leadsOf(skir.DataValue link) {
    final type = link.authoredActualType?.definition;
    final links = catalog?.snapshot.chainInputs.links ?? const [];
    if (!links.any((known) => known.definition == type)) return null;
    final target = switch (link.authoredField("to")) {
      final target? => _wordsOf(target, inside: true),
      null => null,
    };
    return _joined([?target, if (link.hasCondition) "with a condition"]);
  }

  String? _wordsOfRecord(List<skir.FieldValue> fields) {
    final names = fields.where(
      (field) => const {"name", "title", "label"}.contains(field.name),
    );
    for (final field in names) {
      if (_wordsOf(field.value, inside: true) case final name?) return name;
    }
    return _joined([
      for (final field in fields)
        if (_wordsOf(field.value, inside: true) case final words?)
          // A number among other values says nothing without its name, except
          // the three of a place.
          if (field.value.isNumber &&
              fields.length > 1 &&
              field.name.length > 1)
            "${field.name.sentenceCase().toLowerCase()} $words"
          else
            words,
    ]);
  }

  String? _wordsOfAll(Iterable<skir.DataValue> values) =>
      _joined(values.map((value) => _wordsOf(value, inside: true)).nonNulls);

  /// The first few [words] as one line, in which only the end closes a
  /// sentence.
  String? _joined(Iterable<String> words) {
    final told = words.where((words) => words.isNotEmpty).take(3).toList();
    if (told.length < 2) return told.firstOrNull;
    return told
        .map((words) => words.replaceFirst(RegExp(r"[.,;:]+$"), ""))
        .join(", ");
  }
}

extension on skir.DataValue {
  bool get isNumber => switch (authoredPayload) {
    skir.DataValue_integerWrapper() ||
    skir.DataValue_floatWrapper() ||
    skir.DataValue_decimalWrapper() => colorOf(null) == null,
    _ => false,
  };
}

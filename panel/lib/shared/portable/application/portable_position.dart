import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// The stored form of a formula whose text is [source], or unfilled. The Realm
/// adds the references it names when it saves.
skir.DataValue formulaOf(skir.DataValue source) => skir.DataValue.createNamed(
  actualType: skir.formulaUse,
  payload: skir.DataValue.createRecord(
    fields: [skir.FieldValue(name: "source", value: source)],
  ),
);

/// A position in a stored value: the type its [schema] declares there and the
/// [value] stored there, null when nothing is.
///
/// Below the plain value of a `Var` any part may hold a formula instead,
/// which reads that Var's context. Such a part is [computed]: it reads as a
/// computed `Var` of its schema type, and [declared] says so. Every walk over
/// a value goes [below] from its root, so one rule decides where a formula
/// may stand. The Kotlin counterpart is `Position.kt` in typewriter-contracts.
@immutable
final class PortablePosition {
  const PortablePosition.root(this.schema, this.value)
    : _enclosing = null,
      _part = false;

  const PortablePosition._(
    this.schema,
    this.value,
    this._enclosing,
    this._part,
  );

  final skir.TypeUse schema;
  final skir.DataValue? value;

  @override
  bool operator ==(Object other) =>
      other is PortablePosition &&
      other.schema == schema &&
      other.value == value &&
      other._part == _part &&
      const ListEquality<skir.FunctionParameterUse>().equals(
        other._enclosing,
        _enclosing,
      );

  @override
  int get hashCode => Object.hash(schema, _part);

  /// The context formulas here read; null when no Var holds this position.
  final List<skir.FunctionParameterUse>? _enclosing;

  /// Whether this is a part of a plain Var's value that takes a formula.
  final bool _part;

  /// Whether a formula gives this part of a plain Var's value.
  bool get computed => _part && _named?.definition == skir.varComputedCase;

  /// The type the value here must read as.
  skir.TypeUse get declared => computed
      ? skir.TypeUse.wrapNamed(schema.varReading(_enclosing!))
      : schema;

  /// This position holding [value] instead.
  PortablePosition holding(skir.DataValue value) =>
      PortablePosition._(schema, value, _enclosing, _part);

  /// The type of a formula that may replace the whole value here: at a
  /// declared Var, and at any part of a plain one. Null anywhere else.
  skir.NamedTypeUse? get formulaCase {
    final use =
        schema.varUse ?? (_part ? schema.varReading(_enclosing!) : null);
    return use == null
        ? null
        : skir.NamedTypeUse(
            definition: skir.varComputedCase,
            arguments: use.arguments,
          );
  }

  /// A formula for this position that has no source yet, or null where none
  /// may stand.
  skir.DataValue? get unfinishedFormula => switch (formulaCase) {
    final use? => skir.DataValue.createNamed(
      actualType: use,
      payload: skir.DataValue.createRecord(
        fields: [
          skir.FieldValue(
            name: "formula",
            value: formulaOf(skir.DataValue.unfilled),
          ),
        ],
      ),
    ),
    null => null,
  };

  /// Whether the value here is a formula.
  bool get holdsFormula =>
      formulaCase != null && _named?.definition == skir.varComputedCase;

  /// The position one step below this one, whose schema declares [schema] and
  /// which holds [value].
  ///
  /// The value of a plain Var takes no formula of its own, since the Var
  /// around it already has one, and a position that declares a function or a
  /// Var takes its formulas its own way.
  PortablePosition below(skir.TypeUse schema, skir.DataValue? value) {
    final holder = _named?.definition ?? _declaredName;
    final enclosing = holder == skir.varValueCase
        ? _contextOfVar
        : holder == skir.varComputedCase || holder == skir.formulaUse.definition
        ? null
        : _enclosing;
    return PortablePosition._(
      schema,
      value,
      enclosing,
      enclosing != null && holder != skir.varValueCase && schema._takesFormula,
    );
  }

  skir.NamedTypeUse? get _named => switch (value) {
    skir.DataValue_namedWrapper(:final value) => value.actualType,
    _ => null,
  };

  skir.TypeDefinitionId? get _declaredName => switch (declared) {
    skir.TypeUse_namedWrapper(:final value) => value.definition,
    _ => null,
  };

  /// What the formulas of the Var here read: as its schema declares it, else
  /// as its value says.
  List<skir.FunctionParameterUse>? get _contextOfVar {
    final use =
        declared.varUse ??
        _named ??
        switch (declared) {
          skir.TypeUse_namedWrapper(:final value) => value,
          _ => null,
        };
    return switch (use?.arguments.elementAtOrNull(1)) {
      skir.TypeUse_functionWrapper(:final value) => value.context.toList(),
      _ => null,
    };
  }
}

extension on skir.TypeUse {
  bool get _takesFormula {
    final held = switch (this) {
      skir.TypeUse_nullableWrapper(:final value) => value.value,
      _ => this,
    };
    return held is! skir.TypeUse_functionWrapper && varUse == null;
  }
}

extension PlainValues on CheckedEditorCatalog {
  /// A plain value of [type] for a creator to finish: a record starts with its
  /// field defaults and a Var with its plain form, so what lies below can be
  /// edited at once. Everything else starts unfilled, a nullable one too, since
  /// null is a choice of its own.
  skir.DataValue plainValue(skir.TypeUse type) {
    final use = namedUse(type.storedUse);
    if (use == null) return skir.DataValue.unfilled;
    if (use.definition == skir.varDefinition) {
      final held = use.arguments.firstOrNull;
      return held == null
          ? skir.DataValue.unfilled
          : _record(
              skir.NamedTypeUse(
                definition: skir.varValueCase,
                arguments: use.arguments,
              ),
              [skir.FieldValue(name: "value", value: plainValue(held))],
            );
    }
    final representation = published(use.definition)?.definition.representation;
    if (representation is! skir.RepresentationTemplate_recordWrapper ||
        !representation.isInstantiable) {
      return skir.DataValue.unfilled;
    }
    return _record(use, [
      for (final field in fields(selectionOfUse(use)))
        skir.FieldValue(
          name: field.template.key,
          value: field.fallback?.value ?? skir.DataValue.unfilled,
        ),
    ]);
  }

  /// What a value of [type] starts as when [type] is a record that content
  /// decides, or null for any other type. The Realm said what such a record
  /// holds, so nobody has to fill it in as a whole first.
  skir.DataValue? startOfContent(skir.TypeUse? type) =>
      switch (type.withoutNullableWrappers) {
        skir.TypeUse_namedWrapper(:final value) && final use
            when value.definition.typeId is skir.TypeId_contentWrapper =>
          switch (plainValue(use)) {
            skir.DataValue.unfilled => null,
            final start => start,
          },
        _ => null,
      };

  skir.DataValue _record(skir.NamedTypeUse use, List<skir.FieldValue> fields) =>
      skir.DataValue.createNamed(
        actualType: use,
        payload: skir.DataValue.createRecord(fields: fields),
      );
}

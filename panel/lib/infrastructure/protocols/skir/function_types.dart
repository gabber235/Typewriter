/// Reads structural function types.
///
/// A function type names its context slots and parameters; names are part of
/// the type, so two function types agree only when their names and part types
/// agree. A value of a function type is stored as the Formula record. The
/// Kotlin counterpart is the function helpers in `TypeModel.kt` in
/// typewriter-contracts.
library;

import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;

/// The definition of `Var`, whose arguments are its value type and the
/// function type its formulas are the body of. Its id is `VAR_TYPE_ID` in
/// typewriter-contracts.
final varDefinition = skir.TypeDefinitionId(
  typeId: skir.TypeId.createDeclared(value: "acacc4ba2c064f5484d99d06a597d05b"),
  revision: 1,
);

/// The case of `Var` that holds a value as written, in its field `value`.
final varValueCase = varDefinition.member("Value");

/// The case of `Var` that holds a formula, in its field `formula`.
final varComputedCase = varDefinition.member("Computed");

/// The record every function type stores its values as: the body's source and
/// the references inside it. Its id is `FORMULA_TYPE_ID` in typewriter-contracts.
final formulaUse = skir.NamedTypeUse(
  definition: skir.TypeDefinitionId(
    typeId: skir.TypeId.createDeclared(
      value: "a2ac548560b44c90a92d929a273eacc5",
    ),
    revision: 1,
  ),
  arguments: const [],
);

/// What a formula gives whose lines change stored values. Its id is that of
/// `Changes` in typewriter-api.
final changesDefinition = skir.TypeDefinitionId(
  typeId: skir.TypeId.createDeclared(value: "f0700a76e77d403e89e986445f22dcfb"),
  revision: 1,
);

extension TypeUseVar on skir.TypeUse {
  /// This use as a `Var`, through the nullable around it, or null when it is
  /// another type.
  skir.NamedTypeUse? get varUse {
    final held = switch (this) {
      skir.TypeUse_nullableWrapper(:final value) => value.value,
      _ => this,
    };
    return switch (held) {
      skir.TypeUse_namedWrapper(:final value)
          when value.definition == varDefinition =>
        value,
      _ => null,
    };
  }

  /// The `Var` of this type whose formulas read [context].
  skir.NamedTypeUse varReading(Iterable<skir.FunctionParameterUse> context) =>
      skir.NamedTypeUse(
        definition: varDefinition,
        arguments: [
          this,
          skir.TypeUse.createFunction(
            context: context,
            parameters: const [],
            result: this,
          ),
        ],
      );
}

extension TypeUseStoredForm on skir.TypeUse {
  /// Whether a value here is a function body, through the nullable around it.
  bool get holdsFunctionBody => switch (this) {
    skir.TypeUse_nullableWrapper(:final value) =>
      value.value is skir.TypeUse_functionWrapper,
    _ => this is skir.TypeUse_functionWrapper,
  };

  /// The use a value at this position is stored as: a function type stores
  /// its body as a Formula record, every other use stores itself.
  skir.TypeUse get storedUse => this is skir.TypeUse_functionWrapper
      ? skir.TypeUse.wrapNamed(formulaUse)
      : this;
}

extension FunctionTypeUseParts on skir.FunctionTypeUse {
  /// Every type this function mentions: context, then parameters, then result.
  List<skir.TypeUse> get parts => [
    for (final slot in context) slot.type,
    for (final slot in parameters) slot.type,
    result,
  ];

  /// The names of its context, then those of its parameters.
  _SlotNames get _slotNames =>
      (context.map((slot) => slot.name), parameters.map((slot) => slot.name));

  /// Whether [other] has the same context and parameter names, in order.
  bool sameSlots(skir.FunctionTypeUse other) =>
      _sameSlots(_slotNames, other._slotNames);
}

extension FunctionTypeTemplateParts on skir.FunctionTypeTemplate {
  /// Every type this template mentions: context, then parameters, then result.
  List<skir.TypeTemplate> get parts => [
    for (final slot in context) slot.type,
    for (final slot in parameters) slot.type,
    result,
  ];

  /// Whether [use] has the same context and parameter names, in order.
  bool sameSlots(skir.FunctionTypeUse use) => _sameSlots((
    context.map((slot) => slot.name),
    parameters.map((slot) => slot.name),
  ), use._slotNames);

  /// The function use of this template with each part converted by
  /// [convert], or null when any part converts to null.
  skir.TypeUse? toUse(skir.TypeUse? Function(skir.TypeTemplate) convert) {
    skir.FunctionParameterUse? slot(skir.FunctionParameterTemplate template) =>
        switch (convert(template.type)) {
          final type? => skir.FunctionParameterUse(
            name: template.name,
            type: type,
          ),
          null => null,
        };
    final context = [for (final template in this.context) slot(template)];
    final parameters = [for (final template in this.parameters) slot(template)];
    final result = convert(this.result);
    if (result == null || context.contains(null) || parameters.contains(null)) {
      return null;
    }
    return skir.TypeUse.createFunction(
      context: context.nonNulls,
      parameters: parameters.nonNulls,
      result: result,
    );
  }
}

typedef _SlotNames = (Iterable<String>, Iterable<String>);

bool _sameSlots(_SlotNames left, _SlotNames right) =>
    _sameNames(left.$1, right.$1) && _sameNames(left.$2, right.$2);

bool _sameNames(Iterable<String> left, Iterable<String> right) {
  final a = left.toList();
  final b = right.toList();
  if (a.length != b.length) return false;
  for (var index = 0; index < a.length; index++) {
    if (a[index] != b[index]) return false;
  }
  return true;
}

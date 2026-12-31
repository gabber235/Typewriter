import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;

/// A selection that chooses every argument of [use], the stored form of a
/// fully applied type.
skir.TypeSelection selectionOfUse(skir.NamedTypeUse use) => skir.TypeSelection(
  definition: use.definition,
  arguments: [
    for (final (index, argument) in use.arguments.indexed)
      skir.ChosenArgument(parameter: index, type: argument),
  ],
);

/// A selection of [definition] with no argument chosen yet.
skir.TypeSelection selectionOfDefinition(skir.TypeDefinitionId definition) =>
    skir.TypeSelection(definition: definition, arguments: const []);

/// The type that [resource] computes from its content under [name].
skir.TypeUse derivedType(skir.ResourceId resource, String name) =>
    skir.TypeUse.createNamed(
      definition: skir.TypeDefinitionId(
        typeId: skir.TypeId.createContent(
          resource: resource,
          key: skir.ContentKey.wrapDerived(name),
        ),
        revision: 1,
      ),
      arguments: const [],
    );

/// Reads and edits of a stored selection. A selection stores only the
/// arguments a creator chose, keyed by parameter index and kept in parameter
/// order. Whether it is complete depends on the parameters of its
/// definition, which the catalog answers.
extension TypeSelectionArguments on skir.TypeSelection {
  /// Whether this is the default instance, which names no definition. The
  /// panel uses it where it has no type to select, and it is never complete.
  bool get isUnknown => definition == skir.TypeDefinitionId.defaultInstance;

  /// The argument chosen for the parameter at [parameter], or null when that
  /// parameter is unfilled.
  skir.TypeUse? chosenAt(int parameter) => arguments.findByKey(parameter)?.type;

  /// The parameters of this selection's definition as [declaration], its
  /// published declaration, lists them: none for a type a resource declares
  /// (content declarations take no parameters), and null when the definition
  /// is unknown.
  List<skir.TypeParameter>? parametersIn(skir.PublishedType? declaration) =>
      switch (declaration) {
        final declaration? => declaration.definition.parameters.toList(
          growable: false,
        ),
        null when definition.typeId is skir.TypeId_contentWrapper => const [],
        null => null,
      };

  /// Whether a creator has chosen everything this selection needs, read
  /// against [declaration]: an argument for every parameter that is not
  /// derived. A derived parameter never counts as missing, and a stored
  /// choice for one makes the selection invalid, as the realm refuses it.
  bool isFullyChosenIn(skir.PublishedType? declaration) =>
      switch (parametersIn(declaration)) {
        final parameters? => _choosesFor(parameters),
        null => false,
      };

  /// The fully applied type this selection makes, read against [declaration],
  /// or null while an argument is missing. What a creator chose is never
  /// complete for a definition with a derived parameter: only [heldBy] knows
  /// the resource that computes that argument.
  skir.NamedTypeUse? completeUseIn(skir.PublishedType? declaration) {
    final parameters = parametersIn(declaration);
    if (parameters == null || isUnknown) return null;
    if (arguments.any(
      (it) => it.parameter < 0 || it.parameter >= parameters.length,
    )) {
      return null;
    }
    final applied = <skir.TypeUse>[];
    for (var index = 0; index < parameters.length; index++) {
      final argument = chosenAt(index);
      if (argument == null) return null;
      applied.add(argument);
    }
    return skir.NamedTypeUse(definition: definition, arguments: applied);
  }

  /// This selection as the type of [resource], which holds it: every derived
  /// parameter gets the type that [resource] computes under its name.
  skir.TypeSelection heldBy(
    skir.ResourceId resource,
    skir.PublishedType? declaration,
  ) {
    final parameters = parametersIn(declaration);
    if (parameters == null || !parameters.any((it) => it.derived)) return this;
    return skir.TypeSelection(
      definition: definition,
      arguments: [
        for (final (index, parameter) in parameters.indexed)
          if (parameter.derived
                  ? derivedType(resource, parameter.name)
                  : chosenAt(index)
              case final type?)
            skir.ChosenArgument(parameter: index, type: type),
      ],
    );
  }

  /// Whether this selection chooses exactly what a creator chooses for
  /// [parameters]: an argument for every parameter that is not derived, and
  /// none for a derived parameter or for a position [parameters] does not
  /// have.
  bool _choosesFor(List<skir.TypeParameter> parameters) {
    if (isUnknown) return false;
    for (final argument in arguments) {
      final position = argument.parameter;
      if (position < 0 ||
          position >= parameters.length ||
          parameters[position].derived) {
        return false;
      }
    }
    for (final (index, parameter) in parameters.indexed) {
      if (!parameter.derived && chosenAt(index) == null) return false;
    }
    return true;
  }
}

/// What a value is once it is there.
extension PortableNullableTypeUse on skir.TypeUse? {
  skir.TypeUse? get withoutNullableWrappers {
    var current = this;
    while (current is skir.TypeUse_nullableWrapper) {
      current = current.value.value;
    }
    return current;
  }
}

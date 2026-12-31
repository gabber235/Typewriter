part of "checked_editor_catalog.dart";

/// One ownership relation: the [owner] endpoint has one resource, which owns
/// the many resources of the [member] endpoint.
@freezed
abstract class OwnershipRelation with _$OwnershipRelation {
  const factory OwnershipRelation({
    required skir.RelationId relation,
    required skir.EndpointDefinition owner,
    required skir.EndpointDefinition member,
  }) = _OwnershipRelation;
}

/// A link field through which a resource owns other resources, such as the
/// pages of a Book. New members join the owner by linking back through
/// [ownership]'s member endpoint.
@freezed
abstract class OwningField with _$OwningField {
  const factory OwningField({
    required String field,
    required OwnershipRelation ownership,
  }) = _OwningField;

  const OwningField._();

  /// The type every member of this field has, such as Page for Book.pages,
  /// or null when the member endpoint names every resource.
  skir.TypeDefinitionId? get memberType => ownership.member.resource.definition;

  /// The field path below the owner, such as `pages`.
  skir.ValuePath get path =>
      skir.ValuePath(segments: [skir.PathSegment.createField(name: field)]);
}

extension ResourceOwnershipRelation on skir.RelationContract {
  /// Whether this relation belongs to the contract's resource ownership family.
  bool get ownsResources => families.contains(skir.resourceOwnershipFamily);

  /// Whether a person links two resources with this relation: it owns nothing,
  /// and it is no name in content.
  bool get linksResources => !ownsResources && !namesContent;

  /// Whether this relation tells of what a formula or a text names.
  bool get namesContent => families.contains(skir.contentReferenceFamily);
}

/// One thing a person can create. An entry about an event is created as that
/// event, such as "On block break", so [label] and [display] come from the
/// type argument, and [kind] names the type that is created.
@freezed
abstract class CreationChoice with _$CreationChoice {
  const factory CreationChoice({
    required skir.TypeSelection configuration,
    required String label,
    required String kind,
    skir.TypeDisplay? display,
  }) = _CreationChoice;

  const CreationChoice._();

  /// Whether a person typing [term] in lower case looks for this choice.
  bool matches(String term) =>
      label.toLowerCase().contains(term) || kind.toLowerCase().contains(term);
}

/// The choices found so far by catalog identity.
final _creationChoices =
    Expando<Map<skir.TypeDefinitionId, List<CreationChoice>>>();

extension CreationChoices on CheckedEditorCatalog {
  /// What a person can choose from to create a [type]: the type itself, or one
  /// choice per type argument when its bound says which types those are. An
  /// argument is offered only when its type describes itself, since a type
  /// without a description, such as an event the panel sends to read a
  /// position, is not meant for creators. A type that takes any argument stays
  /// one unfinished choice.
  List<CreationChoice> creationChoices(skir.TypeDefinitionId type) =>
      (_creationChoices[this] ??= {})[type] ??= List.unmodifiable(
        _findCreationChoices(type),
      );

  /// What a person can choose from to create an [expected], which may be
  /// abstract or miss its type argument.
  List<CreationChoice> concreteCreationChoices(skir.TypeSelection expected) => [
    for (final concrete in concreteRecordSelections(expected))
      if (concrete.arguments.isNotEmpty && isFullyChosen(concrete))
        creationChoice(concrete)
      else
        ...creationChoices(concrete.definition),
  ];

  /// How [configuration] is named and shown while it is created.
  CreationChoice creationChoice(skir.TypeSelection configuration) {
    final kind = typeDefinitionName(configuration.definition);
    final argument = switch (_boundedParameter(configuration.definition)) {
      final parameter? => namedUse(
        configuration.chosenAt(parameter),
      )?.definition,
      null => null,
    };
    final display = argument == null ? null : typeDisplay(argument);
    if (argument == null || display == null) {
      return CreationChoice(
        configuration: configuration,
        label: typeSelectionName(configuration),
        kind: kind,
        display: selectionDisplay(configuration),
      );
    }
    final name = typeDefinitionName(argument);
    return CreationChoice(
      configuration: configuration,
      label: name,
      kind: kind,
      display: skir.TypeDisplay(
        name: name,
        // Two types can take the same argument, so the row says which it is.
        description: "$kind. ${display.description}",
        icon: display.icon,
        color: display.color,
      ),
    );
  }

  List<CreationChoice> _findCreationChoices(skir.TypeDefinitionId type) {
    final pending = beginSelection(type);
    final parameter = _boundedParameter(type);
    final choices = [
      if (parameter != null)
        for (final candidate in snapshot.types)
          if (_isDescribedRecord(candidate))
            if (completeUse(selectionOfDefinition(candidate.definition.id))
                case final argument?)
              if (chooseArgument(
                    pending,
                    parameter,
                    skir.TypeUse.wrapNamed(argument),
                  )
                  case TypeArgumentAccepted(:final selection))
                creationChoice(selection),
    ];
    return choices.isEmpty ? [creationChoice(pending)] : choices;
  }

  /// The position of the only parameter of [type] a creator fills, when a
  /// bound limits it.
  int? _boundedParameter(skir.TypeDefinitionId type) {
    final open = [
      for (final (index, parameter)
          in (published(type)?.definition.parameters ??
                  const <skir.TypeParameter>[])
              .indexed)
        if (!parameter.derived) (index: index, bounds: parameter.bounds),
    ];
    return switch (open) {
      [(:final index, :final bounds)] when bounds.isNotEmpty => index,
      _ => null,
    };
  }

  bool _isDescribedRecord(skir.PublishedType type) =>
      type.status == skir.DeclarationStatus.ready &&
      type.definition.representation
          is skir.RepresentationTemplate_recordWrapper &&
      type.definition.representation.isInstantiable &&
      type.display.description.trim().isNotEmpty;
}

/// The realm's structure as the catalog declares it: one root type owning the
/// section types, and ownership relations below them. Nothing here names a
/// library type; every fact comes from relation families and the published
/// realm root.
/// Creatable types by catalog identity. A checked catalog is immutable.
final _creatableTypes = Expando<Set<skir.TypeDefinitionId>>();

/// The fields through which an owner owns, by its type and their endpoint.
final _owningFields =
    Expando<
      Map<(skir.TypeSelection, skir.EndpointId), List<AppliedEndpointBinding>>
    >();

extension RealmStructureCatalog on CheckedEditorCatalog {
  /// Ownership relations with exactly one owner endpoint, in catalog order.
  List<OwnershipRelation> get ownershipRelations => [
    for (final relation in snapshot.relations)
      if (relation.ownsResources)
        if (relation.first.cardinality == skir.EndpointCardinality.one &&
            relation.second.cardinality == skir.EndpointCardinality.many)
          OwnershipRelation(
            relation: relation.id,
            owner: relation.first,
            member: relation.second,
          )
        else if (relation.second.cardinality == skir.EndpointCardinality.one &&
            relation.first.cardinality == skir.EndpointCardinality.many)
          OwnershipRelation(
            relation: relation.id,
            owner: relation.second,
            member: relation.first,
          ),
  ];

  /// Whether [selection] is the realm root type.
  bool isRealmRoot(skir.TypeSelection selection) =>
      nominalDefinitions(selection).contains(snapshot.realmRoot);

  /// Whether [selection] is a section type: a member type of an ownership
  /// relation whose owner is the realm root.
  bool isRealmSection(skir.TypeSelection selection) {
    final nominal = nominalDefinitions(selection);
    return ownershipRelations.any(
      (ownership) =>
          endpointAdmits(ownership.owner, snapshot.realmRoot) &&
          switch (ownership.member.resource.definition) {
            final member? => nominal.contains(member),
            null => true,
          },
    );
  }

  /// Whether the realm creates [selection] itself, so that nobody can create or
  /// delete one: its root, its sections and the values of the game.
  bool isCreatedByRealm(skir.TypeSelection selection) =>
      isRealmRoot(selection) ||
      isRealmSection(selection) ||
      nominalDefinitions(selection).contains(snapshot.gameValue);

  /// Whether resources of [definition] fit [endpoint] by definition alone:
  /// a nominal subtype of the definition it names, and every resource when it
  /// names none.
  bool endpointAdmits(
    skir.EndpointDefinition endpoint,
    skir.TypeDefinitionId definition,
  ) => switch (endpoint.resource.definition) {
    final named? => isNominalSubtype(definition, named),
    null => true,
  };

  /// Concrete, ready resource types: the realm root and every concrete record
  /// type that is a member of an ownership relation, in catalog order.
  List<skir.TypeDefinitionId> get concreteResourceTypes {
    final members = [
      for (final ownership in ownershipRelations) ownership.member,
    ];
    bool concreteRecord(skir.PublishedType published) =>
        published.status == skir.DeclarationStatus.ready &&
        switch (published.definition.representation) {
          final skir.RepresentationTemplate_recordWrapper record =>
            record.isInstantiable,
          _ => false,
        };
    return [
      for (final published in snapshot.types)
        if (concreteRecord(published) &&
            (published.definition.id == snapshot.realmRoot ||
                members.any(
                  (member) => endpointAdmits(member, published.definition.id),
                )))
          published.definition.id,
    ];
  }

  /// Concrete resource types a person may create, in catalog order:
  /// everything the realm does not create itself. Derived once per catalog.
  Set<skir.TypeDefinitionId> get creatableTypes =>
      _creatableTypes[this] ??= Set.unmodifiable(
        concreteResourceTypes.where(
          (type) => !isCreatedByRealm(beginSelection(type)),
        ),
      );

  /// Whether a resource of [owner] can own one of [member] through
  /// [ownership], as the fields of both declare. What a choice of arguments
  /// could still make fit counts too.
  bool canOwn(
    skir.TypeSelection owner,
    OwnershipRelation ownership,
    skir.TypeSelection member,
  ) {
    final fields = (_owningFields[this] ??= {}).putIfAbsent(
      (owner, ownership.owner.id),
      () => endpointBindings(owner)
          .where((binding) => binding.template.endpoint == ownership.owner.id)
          .toList(growable: false),
    );
    final accepted =
        fields.isEmpty ||
        fields.any(
          (field) => switch (field.target) {
            final target? when field.isAvailable =>
              fits(member, target) != ResourceFit.no,
            _ => false,
          },
        );
    // A member can ask for a narrower owner than the owner asks of its members.
    return accepted &&
        endpointBindings(member)
            .where(
              (binding) => binding.template.endpoint == ownership.member.id,
            )
            .every(
              (binding) => switch (binding.target) {
                final asked? => fits(owner, asked) != ResourceFit.no,
                null => true,
              },
            );
  }

  /// The link fields through which resources of [selection] own others, in
  /// field order. A field qualifies when its links are the owner endpoint of
  /// an ownership relation.
  List<OwningField> owningFields(skir.TypeSelection selection) {
    final relations = {
      for (final ownership in ownershipRelations) ownership.owner.id: ownership,
    };
    final fields = <OwningField>[];
    for (final binding in endpointBindings(selection)) {
      final ownership = relations[binding.template.endpoint];
      final field =
          switch (binding.template.relativePath.segments.firstOrNull) {
            skir.FieldPatternSegment_fieldWrapper(:final value) => value.name,
            _ => null,
          };
      if (ownership == null || field == null) continue;
      if (fields.any((existing) => existing.field == field)) continue;
      fields.add(OwningField(field: field, ownership: ownership));
    }
    return fields;
  }

  /// The owning field of [selection] at [path], such as Book.pages.
  OwningField? owningFieldAt(
    skir.TypeSelection selection,
    skir.ValuePath path,
  ) {
    final field = switch (path.segments.singleOrNull) {
      skir.PathSegment_fieldWrapper(:final value) => value.name,
      _ => null,
    };
    return owningFields(selection)
        .where((candidate) => candidate.field == field)
        .firstOrNull;
  }

  /// Whether the catalog declares a presentation for [selection] in exactly
  /// [role]. Role fallbacks do not count, so a resource has a workspace or
  /// navigator only when its type declares one.
  bool declaresPresentation(
    skir.TypeSelection selection,
    skir.PresentationRole role,
  ) => _selectWithinRole(selection, role) is! MissingEditorPresentation;

  /// Whether [resources] shows a member of the type [member].
  bool shows(skir.ResourcesElement resources, skir.TypeSelection member) =>
      !resources.onlyWithWorkspace ||
      declaresPresentation(member, skir.PresentationRole.workspace);
}

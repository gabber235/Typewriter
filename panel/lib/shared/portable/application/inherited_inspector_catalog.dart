part of "checked_editor_catalog.dart";

/// Reuses canonical layout members without copying their controls or source scope.
extension InheritedInspectorCatalog on CheckedEditorCatalog {
  CheckedInheritableLayout _checkInheritableLayout(
    skir.PresentationMaterial material,
  ) {
    final nodes = <String, skir.PresentationNode>{};
    String? problem;
    final declaredParts = <skir.PresentationPartId>{};
    final declarations = <String>{};
    final ambiguous = <String>{};
    void index(skir.PresentationNode node) {
      if (node.element.givenPart case final key?) {
        declaredParts.add(key);
        declarations.add(node.nodeId);
      }
      final previous = nodes[node.nodeId];
      if (ambiguous.contains(node.nodeId) ||
          (previous != null && previous != node)) {
        problem ??= "the source node id ${node.nodeId} is ambiguous";
        ambiguous.add(node.nodeId);
        nodes.remove(node.nodeId);
      } else {
        nodes[node.nodeId] = node;
      }
      for (final child in node.nestedPresentationNodes) {
        index(child);
      }
    }

    index(material.layout);
    final ids = material.inheritableNodes.toSet();
    if (ids.length != material.inheritableNodes.length) {
      problem ??= "the inherited membership repeats a source node";
    }
    final eligible = <String>{};
    void admit(String id) {
      if (!eligible.add(id) && ids.contains(id)) {
        problem ??= "the inherited member $id appears more than once";
      }
    }

    final ancestry = <String, List<String>>{};
    final ownerRemainders = <String>[];
    final canonicalFields = <String>{};
    void checkOwner(skir.PresentationPartId key) {
      final subject = material.subject;
      if (key.name.trim().isEmpty ||
          subject is! skir.TypeTemplate_namedWrapper ||
          !isNominalSubtype(subject.value.definition, key.owner)) {
        problem ??= "the part key has an incompatible declaring owner";
      }
    }

    void visit(skir.PresentationNode node, [List<String> parents = const []]) {
      ancestry[node.nodeId] = parents;
      if (node.boundControl != null) {
        if (node.boundControl!.binding.path.segments.singleOrNull
            case skir.PathSegment_fieldWrapper(:final value)) {
          canonicalFields.add(value.name);
        }
        admit(node.nodeId);
        return;
      }
      if (node.header != null ||
          node.properties.enabledIf != null ||
          node.properties.readOnly) {
        return;
      }
      switch (node.element) {
        case skir.PresentationElement_partWrapper(:final value):
          admit(node.nodeId);
          checkOwner(value.key);
        case skir.PresentationElement_partValueWrapper(:final value):
          admit(node.nodeId);
          checkOwner(value.key);
        case skir.PresentationElement_remainingFieldsWrapper():
          admit(node.nodeId);
          ownerRemainders.add(node.nodeId);
        case skir.PresentationElement_childrenWrapper() ||
            skir.PresentationElement_sectionWrapper() ||
            skir.PresentationElement_tabsWrapper():
          admit(node.nodeId);
          for (final child in node.presentationBodyNodes) {
            visit(child, [...parents, node.nodeId]);
          }
        default:
          break;
      }
    }

    visit(material.layout);
    for (final id in ids) {
      if (!nodes.containsKey(id)) {
        problem ??= "the source node $id is missing";
      } else if (!eligible.contains(id)) {
        problem ??= "the source node $id is outside neutral owner layout";
      }
    }
    final subject = material.subject;
    final owner = subject is skir.TypeTemplate_namedWrapper
        ? published(subject.value.definition)
        : null;
    for (final id in ids) {
      final node = nodes[id];
      final control = node?.boundControl;
      if (control == null) continue;
      final segments = control.binding.path.segments;
      final field = segments.singleOrNull;
      if (control.binding.bindingId != configuredValueBindingId ||
          field is! skir.PathSegment_fieldWrapper) {
        problem ??= "the source control does not bind a direct owner field";
        continue;
      }
      final declared = owner?.effectiveFields
          .where((entry) => entry.key == field.value.name)
          .singleOrNull;
      if (declared == null) {
        problem ??= "the declaring subject has no matching field";
        continue;
      }
    }
    final remainderCount = ids.isEmpty ? 0 : ownerRemainders.length;
    if (remainderCount == 1) {
      if (!ids.contains(ownerRemainders.single)) {
        problem ??= "the inherited structure omits its owner remainder";
      }
      if (ids.any(
        (id) => ancestry[id]?.any((parent) => !ids.contains(parent)) ?? false,
      )) {
        problem ??= "the inherited structure omits a neutral ancestor";
      }
    }
    for (final id in declarations) {
      if (!ids.contains(id)) {
        problem ??= "the reusable part declaration $id is not published";
      } else if (!eligible.contains(id)) {
        problem ??=
            "the reusable part declaration $id is outside neutral owner layout";
      }
    }
    final definitions = <skir.PresentationPartId>{};
    for (final id in ids) {
      if (nodes[id]?.element.givenPart case final key?
          when !definitions.add(key)) {
        problem ??= "the material repeats a part definition";
      }
    }
    return CheckedInheritableLayout(
      nodes: nodes,
      inheritableNodes: ids,
      remainderCount: remainderCount,
      canonicalFields: canonicalFields,
      declaredParts: declaredParts,
      diagnostic: problem,
    );
  }

  String? _partBodyProblem(
    skir.PresentationNode body,
    skir.PresentationMaterial material,
  ) {
    final owner = AuthoredBindingAddress(
      root: AuthoredBindingRoot.local(configuredValueBindingId),
      path: const [],
    );
    String? problem;
    final subject = material.subject;
    final declaredFields = subject is skir.TypeTemplate_namedWrapper
        ? published(subject.value.definition)?.effectiveFields
              .map((field) => field.key)
              .toSet()
        : null;
    AuthoredPresentationIndex.build(
      body,
      {configuredValueBindingId: owner},
      sources: material.collectionSources,
      onEditableBinding: (binding, address) {
        final field = address?.fieldBelow(owner);
        if (field == null || declaredFields?.contains(field) != true) {
          problem ??=
              "the part body has an unresolved, foreign, or whole owner editor";
        }
      },
      onPart: (node, part, aliases) {
        final address = aliases[configuredValueBindingId];
        if (address == null ||
            (address != owner && address.fieldBelow(owner) == null)) {
          problem ??= "the nested part owner is unresolved or foreign";
        }
        return part.body != null;
      },
    );
    return problem;
  }

  Iterable<SelectedEditorPresentation> _memberMaterials(
    skir.TypeSelection owner,
    skir.PresentationRole role,
  ) sync* {
    final matches = _presentationTargetsOf(owner);
    for (final material in snapshot.presentationMaterials) {
      if (material.role != role ||
          !matches(material.target) ||
          !_fieldMaterialSubjectMatches(material, owner)) {
        continue;
      }
      final descriptor = snapshot.presentations
          .where((entry) => entry.id == material.provider)
          .firstOrNull;
      if (descriptor == null) continue;
      yield SelectedEditorPresentation(
        requestedRole: role,
        resolvedRole: role,
        descriptor: descriptor,
        material: material,
      );
    }
  }

  List<SelectedEditorPresentation> _rankMemberMaterials(
    List<SelectedEditorPresentation> candidates,
  ) {
    final descriptors = <skir.PresentationId, skir.PresentationDescriptor>{
      for (final candidate in candidates)
        candidate.descriptor.id: candidate.descriptor,
    };
    final winners = _rankPresentationDescriptors(descriptors.values.toList())
        .map((entry) => entry.id)
        .toSet();
    return candidates
        .where((candidate) => winners.contains(candidate.descriptor.id))
        .toList();
  }

  /// The structural problem of a member material. Its expressions were
  /// checked when Realm built it.
  String? _memberProblem(skir.PresentationMaterial material) =>
      _inheritableViews[material]!.diagnostic;

  /// Continues only through strictly less specific named inspector targets.
  EditorInspectorLayoutSelection nextInspectorLayout({
    required skir.TypeSelection actualOwner,
    required skir.PresentationTarget below,
    skir.PresentationRole role = skir.PresentationRole.inspector,
  }) {
    if (role != skir.PresentationRole.inspector) {
      return const MissingEditorInspectorLayout();
    }
    final candidates = _rankMemberMaterials([
      for (final candidate in _memberMaterials(actualOwner, role))
        if (candidate.descriptor.target
                is skir.PresentationTarget_namedWrapper &&
            _isMoreSpecific(below, candidate.descriptor.target) &&
            _inheritableViews[candidate.material]!.remainderCount == 1)
          candidate,
    ]);
    if (candidates.isEmpty) return const MissingEditorInspectorLayout();
    if (candidates.length != 1) {
      return ConflictingEditorInspectorLayout(
        candidates: candidates.map((entry) => entry.descriptor.id).toList(),
      );
    }
    final selected = candidates.single;
    final problem = _memberProblem(selected.material);
    if (problem != null) {
      return InvalidEditorInspectorLayout(
        diagnostic:
            "Inherited inspector ${selected.descriptor.id.namespace}:${selected.descriptor.id.name}: $problem",
      );
    }
    return SelectedEditorInspectorLayout(
      descriptor: selected.descriptor,
      material: selected.material,
      inheritableNodes: _inheritableViews[selected.material]!.inheritableNodes,
    );
  }

  /// The materials for [role] that say what [key] is for [owner].
  List<SelectedEditorPresentation> _partMaterials(
    skir.TypeSelection owner,
    skir.PresentationPartId key,
    skir.PresentationRole role, {
    skir.PresentationTarget? below,
  }) => [
    for (final candidate in _memberMaterials(owner, role))
      if (below == null || _isMoreSpecific(below, candidate.descriptor.target))
        if (_inheritableViews[candidate.material] case final view?
            when (view.diagnostic != null &&
                    view.declaredParts.contains(key)) ||
                view.inheritableNodes.any(
                  (id) => view.nodes[id]?.element.givenPart == key,
                ))
          candidate,
  ];

  /// Whether a type nearer to [owner] than the one [presentation] is for says
  /// something about a piece of it. What is only put beside its ground leaves
  /// what lies on that ground as it is, so that does not count.
  bool changesPieces(
    skir.TypeSelection owner,
    SelectedEditorPresentation presentation,
  ) => _piecesChanged[(owner, presentation.descriptor.id)] ??= () {
    final beside = presentation.material.layout.partsBesideGround;
    return _memberMaterials(owner, presentation.resolvedRole).any(
      (candidate) =>
          candidate.descriptor.pieces &&
          _isMoreSpecific(
            candidate.descriptor.target,
            presentation.descriptor.target,
          ) &&
          switch (_inheritableViews[candidate.material]) {
            final view? when view.diagnostic == null => !beside.containsAll(
              view.declaredParts,
            ),
            _ => true,
          },
    );
  }();

  /// The value the nearest type gives [key].
  EditorPartValue partValue(
    skir.TypeSelection owner,
    skir.PresentationPartId key,
    skir.PresentationRole role,
  ) => _partValues[(owner, key, role)] ??= _resolveValue(owner, key, role);

  EditorPartValue _resolveValue(
    skir.TypeSelection owner,
    skir.PresentationPartId key,
    skir.PresentationRole role,
  ) {
    EditorPartValue failed(String problem) =>
        (value: null, material: null, problem: "${key.name}: $problem");
    final winners = _rankMemberMaterials(_partMaterials(owner, key, role));
    if (winners.isEmpty) return (value: null, material: null, problem: null);
    if (winners.length > 1) {
      final names = winners.map(
        (entry) =>
            "${entry.descriptor.id.namespace}:${entry.descriptor.id.name}",
      );
      return failed(
        "${names.join(" and ")} both say what it is. Say it for this type too",
      );
    }
    final material = winners.single.material;
    if (_memberProblem(material) case final problem?) return failed(problem);
    final view = _inheritableViews[material]!;
    for (final id in view.inheritableNodes) {
      if (view.nodes[id]?.element
          case skir.PresentationElement_partValueWrapper(:final value)
          when value.key == key) {
        return (value: value.value, material: material, problem: null);
      }
    }
    return failed("it is a layout, not a value");
  }

  /// Resolves one atomic body and the fallback fields suppressed by replacements.
  EditorPartPresentationSelection partPresentation(
    skir.TypeSelection actualOwner,
    skir.PresentationPartId key,
    skir.PresentationRole role, {
    EditorPartDeclaration? local,
  }) => local != null
      ? _resolvePart(actualOwner, key, role, local, const {})
      : _parts[(actualOwner, key, role)] ??= _resolvePart(
          actualOwner,
          key,
          role,
          null,
          const {},
        );

  EditorPartPresentationSelection _resolvePart(
    skir.TypeSelection owner,
    skir.PresentationPartId key,
    skir.PresentationRole role,
    EditorPartDeclaration? local,
    Set<skir.PresentationPartId> active, {
    skir.PresentationTarget? below,
    bool bounded = false,
  }) {
    String diagnostic(String problem) => "Part ${key.name}: $problem";
    if (active.contains(key)) {
      return InvalidEditorPartPresentation(
        diagnostic: diagnostic(
          "recursive part calls (${[...active.map((entry) => entry.name), key.name].join(' → ')})",
        ),
      );
    }
    if (!isNominalSubtype(
      selected(owner)?.definition.id ?? key.owner,
      key.owner,
    )) {
      return InvalidEditorPartPresentation(
        diagnostic: diagnostic("the key does not belong to this record"),
      );
    }
    final candidates = _partMaterials(owner, key, role, below: below);
    final winners = local == null
        ? _rankMemberMaterials(candidates)
        : <SelectedEditorPresentation>[];
    if (local == null && winners.isEmpty) {
      return const MissingEditorPartPresentation();
    }
    if (winners.length > 1) {
      return ConflictingEditorPartPresentation(
        candidates: winners.map((entry) => entry.descriptor.id).toList(),
      );
    }
    final material = local?.material ?? winners.single.material;
    final problem = _memberProblem(material);
    if (problem != null) {
      return InvalidEditorPartPresentation(diagnostic: diagnostic(problem));
    }
    final bodies = local != null
        ? [local.body]
        : [
            for (final id in _inheritableViews[material]!.inheritableNodes)
              if (_inheritableViews[material]!.nodes[id]?.element
                  case skir.PresentationElement_partWrapper(:final value)
                  when value.key == key && value.body != null)
                value.body!,
          ];
    if (bodies.isEmpty) {
      return InvalidEditorPartPresentation(
        diagnostic: diagnostic("it is a value, not a layout"),
      );
    }
    final body = bodies.single;
    final bodyProblem = _partBodyProblem(body, material);
    if (bodyProblem != null) {
      return InvalidEditorPartPresentation(diagnostic: diagnostic(bodyProblem));
    }
    if (bounded) {
      return SelectedEditorPartPresentation(
        key: key,
        material: material,
        body: body,
        editedFields: const {},
        fallbackFields: const {},
        claimedParts: {key},
      );
    }
    final origin = AuthoredBindingAddress(
      root: AuthoredBindingRoot.local(configuredValueBindingId),
      path: const [],
    );
    final edited = <String>{};
    final independent = <String>{};
    final atomic = <String>{};
    final fallback = <String>{};
    final claimedParts = <skir.PresentationPartId>{key};
    String? footprintProblem;
    final nextActive = {...active, key};
    AuthoredPresentationIndex.build(
      body,
      {configuredValueBindingId: origin},
      sources: material.collectionSources,
      onEditableBinding: (binding, address) {
        final field = address?.fieldBelow(origin);
        if (field == null) {
          footprintProblem ??=
              "the body has an unresolved, foreign, or whole owner editor";
        } else {
          independent.add(field);
          edited.add(field);
        }
      },
      onPart: (node, part, aliases) {
        final address = aliases[configuredValueBindingId];
        if (address == null) {
          footprintProblem ??= "the nested part owner is unresolved";
          return false;
        }
        final projected = address.fieldBelow(origin);
        if (address != origin && projected == null) {
          footprintProblem ??= "the nested part owner is foreign";
          return false;
        }
        // Nested records have separate part namespaces and reserve their containing field.
        var nestedOwner = owner;
        if (projected != null) {
          final type = valueTypeAt(
            owner,
            skir.ValuePath(
              segments: [
                for (final step in address.path)
                  switch (step) {
                    ExactAuthoredPathStep(:final segment) => segment,
                    AnyAuthoredItem() => skir.PathSegment.createItem(
                      id: skir.ItemId(value: "footprint"),
                    ),
                  },
              ],
            ),
          );
          if (type is! skir.TypeUse_namedWrapper) {
            footprintProblem ??= "the nested part record type is unavailable";
            return false;
          }
          nestedOwner = selectionOfUse(type.value);
        }
        final nested = _resolvePart(
          nestedOwner,
          part.key,
          role,
          part.body == null
              ? null
              : EditorPartDeclaration(material: material, body: part.body!),
          address == origin ? nextActive : const {},
          bounded: projected != null,
        );
        if (nested is SelectedEditorPartPresentation) {
          if (projected != null) {
            if (atomic.contains(projected)) {
              footprintProblem ??=
                  "the body contains overlapping atomic part editors";
            }
            atomic.add(projected);
            edited.add(projected);
            fallback.add(projected);
          } else {
            if (claimedParts.intersection(nested.claimedParts).isNotEmpty) {
              footprintProblem ??=
                  "the body contains overlapping atomic part keys";
            }
            claimedParts.addAll(nested.claimedParts);
            if (edited.intersection(nested.editedFields).isNotEmpty) {
              footprintProblem ??=
                  "the body contains overlapping atomic part editors";
            }
            atomic.addAll(nested.editedFields);
            edited.addAll(nested.editedFields);
            fallback.addAll(nested.fallbackFields);
          }
        } else {
          footprintProblem ??= nested is InvalidEditorPartPresentation
              ? nested.diagnostic
              : "the nested part ${part.key.name} is unavailable or ambiguous";
        }
        return false;
      },
    );
    if (independent.intersection(atomic).isNotEmpty) {
      footprintProblem ??= "the body contains overlapping atomic part editors";
    }
    if (footprintProblem != null) {
      return InvalidEditorPartPresentation(
        diagnostic: diagnostic(footprintProblem!),
      );
    }
    // A replacement suppresses the selected ancestor chain, never losing same target alternatives.
    final inherited = _resolvePart(
      owner,
      key,
      role,
      null,
      active,
      below: material.target,
    );
    switch (inherited) {
      case SelectedEditorPartPresentation():
        fallback.addAll(inherited.fallbackFields);
      case InvalidEditorPartPresentation(:final diagnostic):
        return InvalidEditorPartPresentation(diagnostic: diagnostic);
      case ConflictingEditorPartPresentation():
        return inherited;
      case MissingEditorPartPresentation():
        break;
    }
    fallback.addAll(edited);
    return SelectedEditorPartPresentation(
      key: key,
      material: material,
      body: body,
      editedFields: edited,
      fallbackFields: fallback,
      claimedParts: claimedParts,
    );
  }
}

extension _GivenPart on skir.PresentationElement? {
  /// The part this says what it is, or null when it only asks for one.
  skir.PresentationPartId? get givenPart => switch (this) {
    skir.PresentationElement_partWrapper(:final value)
        when value.body != null =>
      value.key,
    skir.PresentationElement_partValueWrapper(:final value) => value.key,
    _ => null,
  };
}

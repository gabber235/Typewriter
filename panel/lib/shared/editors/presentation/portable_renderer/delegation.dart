part of "../portable_presentation_renderer.dart";

extension _PortableDelegationRendering on PortablePresentationNodeRenderer {
  Widget _renderPolymorphicMatch(
    skir.PolymorphicMatchElement element,
    PortablePresentationScope childScope,
  ) {
    final value = childScope.read(element.binding);
    final actual = switch (value) {
      skir.DataValue_namedWrapper(:final value) => skir.TypeUse.wrapNamed(
        value.actualType,
      ),
      _ => null,
    };
    if (actual == null) {
      final fallback = element.fallback;
      return fallback == null
          ? const SizedBox.shrink()
          : PortablePresentationNodeRenderer(node: fallback, scope: childScope);
    }
    final selected = element.cases
        .where(
          (candidate) =>
              childScope.catalog?.isReadableAs(
                actual,
                candidate.concreteType,
              ) ??
              actual == candidate.concreteType,
        )
        .firstOrNull;
    final node = selected?.child ?? element.fallback;
    if (node == null) return const SizedBox.shrink();
    final nested = childScope.withBinding(
      element.binding,
      element.scopeBinding,
    );
    return nested == null
        ? _diagnostic("The polymorphic value is unavailable")
        : PortablePresentationNodeRenderer(node: node, scope: nested);
  }

  EditorSelection selectInvocation(
    skir.PresentationInvocation invocation,
    PortablePresentationScope caller,
  ) {
    final catalog = caller.catalog;
    if (catalog == null) {
      return const EditorSelection.failed(
        "The presentation catalog is unavailable",
      );
    }
    var nested = caller;
    skir.TypeSelection? target;
    for (final argument in invocation.arguments) {
      final value = nested.read(argument.binding);
      if (target == null && value is skir.DataValue_namedWrapper) {
        target = selectionOfUse(value.value.actualType);
      }
      final rebound = nested.withArgument(argument.binding, argument.input);
      if (rebound == null) {
        return const EditorSelection.failed(
          "A presentation argument is unavailable",
        );
      }
      nested = rebound;
    }
    target ??= switch (nested
        .bindings[configuredValueBindingId]
        ?.value
        .authoredActualType) {
      final actual? => selectionOfUse(actual),
      null => null,
    };
    final host = caller.host;
    final resource = caller.resource;
    final projectionHost = switch (host) {
      final PortableCollectionProjectionHost value => value,
      _ => null,
    };
    if (projectionHost != null && resource != null) {
      target ??= projectionHost
          .projectResource(resource, context: caller.invocation)
          ?.configuration;
    }
    final material = target == null
        ? null
        : catalog.presentationMaterial(invocation.presentationId, target);
    if (material == null) {
      return const EditorSelection.failed(
        "The invoked presentation is unavailable",
      );
    }
    if (nested.isPresentedBy(invocation.presentationId)) {
      return const EditorSelection.failed(
        "The invoked presentation is recursive",
      );
    }
    return EditorSelection.ready(
      node: material.layout,
      scope: nested
          .withActivePresentation(invocation.presentationId)
          .withMaterial(material),
    );
  }

  Widget _renderInvocation(
    skir.PresentationInvocation invocation,
    PortablePresentationScope childScope,
  ) => selectInvocation(invocation, childScope).render();

  /// Resolves the owning record's field presentation before the value type's
  /// default. Field conflicts remain diagnostics; only a missing declaration
  /// proceeds to the type default and generated native control fallback.
  EditorSelection selectDefault(
    skir.DefaultPresentationElement element,
    PortablePresentationScope caller,
  ) {
    if (caller.isOpened(element.control.binding)) {
      return selectTypeDefault(element, caller);
    }
    final owner = caller.recordOwning(element.control.binding);
    if (element.presentationId != null) {
      return selectTypeDefault(element, caller, field: owner?.field);
    }
    final checked = caller.catalog;
    if (owner != null && checked != null) {
      final selected = checked.fieldPresentation(
        owner.type,
        owner.field,
        caller.role ?? skir.PresentationRole.inspector,
      );
      switch (selected) {
        case SelectedEditorFieldPresentation():
          return selectInherited(selected, owner, element.control, caller);
        case ConflictingEditorFieldPresentation():
          return EditorSelection.failed(
            "Field ${owner.field} has conflicting presentations",
          );
        case InvalidEditorFieldPresentation(:final diagnostic):
          return EditorSelection.failed(diagnostic);
        case MissingEditorFieldPresentation():
          break;
      }
    }
    return selectTypeDefault(
      element,
      caller,
      field: owner == null ? null : _fieldName(owner.field, caller),
    );
  }

  EditorSelection selectInherited(
    SelectedEditorFieldPresentation selected,
    PortableRecordFieldOwner owner,
    skir.BoundControl request,
    PortablePresentationScope caller,
  ) {
    final active = ActiveFieldPresentation(
      identity: selected.identity,
      owner: owner.address,
    );
    if (caller.activeFieldPresentations.contains(active)) {
      return EditorSelection.failed(
        "Field ${owner.field} presentation inheritance is recursive",
      );
    }
    final nested = owner.scope
        .withMaterialContext(selected.material)
        .copyWith(
          activeFieldPresentations: {
            ...caller.activeFieldPresentations,
            active,
          },
        )
        .withAuthoredFragment(
          selected.node,
          includeRootPrefix: request.prefix == null,
        );
    return EditorSelection.ready(
      node: selected.node,
      scope: nested,
      fieldAssociation: _resolveFieldAssociation(
        inherited: selected.node.boundControl!,
        inheritedScope: nested,
        local: request,
        localScope: caller,
        field: _fieldName(owner.field, caller),
      ),
    );
  }

  EditorSelection selectTypeDefault(
    skir.DefaultPresentationElement element,
    PortablePresentationScope caller, {
    String? field,
  }) {
    final association = caller
        .associationFor(element.control)
        .withFallbackLabel(field);
    final controlScope = caller.copyWith(
      associatedControl: element.control,
      fieldAssociation: association,
    );
    final expected = controlScope.expectedType(element.control.binding);
    final opened = caller.isOpened(element.control.binding);
    // Whether it is there at all comes before what it looks like: a type can
    // only present a value that is there.
    if (!opened &&
        element.presentationId == null &&
        expected is skir.TypeUse_nullableWrapper) {
      return EditorSelection.ready(
        node: skir.PresentationNode(
          nodeId: "${node.nodeId}.optional",
          properties: skir.PresentationProperties.defaultInstance,
          element: skir.PresentationElement.wrapNullableInput(
            skir.NullableControl(
              control: element.control,
              emptyText: null,
              clearLabel: null,
              valuePresentation: skir.PresentationNode(
                nodeId: "${node.nodeId}.present",
                properties: skir.PresentationProperties.defaultInstance,
                element: skir.PresentationElement.createDefaultPresentation(
                  control: _generatedControl(element.control.binding),
                  presentationId: null,
                ),
                header: null,
              ),
            ),
          ),
          header: null,
        ),
        scope: controlScope,
        fieldAssociation: association,
      );
    }
    final nested = controlScope.withConfiguredValue(element.control.binding);
    if (nested == null) {
      return const EditorSelection.failed(
        "This field cannot be shown here. What is saved in it stays.",
      );
    }
    final selection = _selectionFor(element.control.binding, controlScope);
    final checked = controlScope.catalog;
    final choice = _kindChoice(element.control.binding, controlScope, nested);
    if (selection != null && checked != null) {
      // A kind with a presentation of its own shows by it within the choice, or
      // nothing would offer the other kinds.
      final material = element.presentationId == null
          ? _openTypeMaterial(element.control.binding, controlScope, nested) ??
                (choice == null ? _inspectorMaterial(checked, selection) : null)
          : checked.presentationMaterial(element.presentationId!, selection);
      if (material != null) {
        if (nested.isPresentedBy(material.provider)) {
          if (element.presentationId != null) {
            return const EditorSelection.failed(
              "Presentation delegation is recursive",
            );
          }
        } else {
          return EditorSelection.ready(
            node: material.layout,
            scope: nested
                .withActivePresentation(material.provider)
                .withMaterial(material),
            guidance: ScopedEditorGuidance(
              control: element.control,
              scope: controlScope,
            ),
          );
        }
      }
    }
    if (choice != null) {
      return EditorSelection.ready(
        node: choice,
        scope: nested.withActivePresentation(_kindChoiceId),
        fieldAssociation: association,
      );
    }
    if (_onlyField(selection, nested) case final only?) {
      // In a list, one of several kinds is known by its kind, not by what it
      // holds. Elsewhere the name of the field stands above it.
      final inList =
          controlScope
                  .location(element.control.binding)
                  ?.path
                  .segments
                  .lastOrNull
              is skir.PathSegment_itemWrapper;
      final named = inList && association.label == null && selection != null
          ? association.withFallbackLabel(
              controlScope.kindNameOf(selection.definition),
            )
          : association;
      return EditorSelection.ready(
        node: skir.PresentationNode(
          nodeId: "${node.nodeId}.$only",
          properties: skir.PresentationProperties.defaultInstance,
          element: skir.PresentationElement.createDefaultPresentation(
            control: _generatedControl(element.control.binding._field(only)),
            presentationId: null,
          ),
          header: null,
        ),
        scope: controlScope,
        fieldAssociation: named,
        // What is wrong with the record still shows here.
        guidance: ScopedEditorGuidance(
          control: element.control,
          scope: controlScope.copyWith(
            fieldAssociation: const ResolvedFieldAssociation(),
          ),
        ),
      );
    }
    final generated =
        _defaultElement(
          (opened ? expected.withoutNullableWrappers : expected) ??
              _typeUseForSelection(checked, selection),
          element.control,
          controlScope,
        ) ??
        // What the panel fills in itself, such as where a capture puts its
        // result.
        _fixedValue(
          "This cannot be changed here",
          element.control,
          controlScope,
        );
    return EditorSelection.ready(
      node: skir.PresentationNode(
        nodeId: "${node.nodeId}.default",
        properties: skir.PresentationProperties.defaultInstance,
        element: generated,
        header: null,
      ),
      scope: controlScope,
      fieldAssociation: association,
    );
  }

  /// The choice between the kinds of the type declared at [reference], for a
  /// type that says nothing about how it is edited. Within it a kind shows its
  /// own fields.
  skir.PresentationNode? _kindChoice(
    skir.BindingRef reference,
    PortablePresentationScope scope,
    PortablePresentationScope nested,
  ) {
    final declared = scope.expectedType(reference).withoutNullableWrappers;
    final catalog = scope.catalog;
    if (catalog == null ||
        declared is! skir.TypeUse_namedWrapper ||
        // A value and a formula are two ways to give the same thing.
        declared.value.definition == skir.varDefinition ||
        !catalog.hasKinds(declared.value.definition) ||
        catalog.enumCases(declared.value.definition) != null ||
        nested.isPresentedBy(_kindChoiceId) ||
        _knownConcreteTypes(reference, scope, null).isEmpty) {
      return null;
    }
    return skir.PresentationNode(
      nodeId: "${node.nodeId}.kind",
      properties: skir.PresentationProperties.defaultInstance,
      element: skir.PresentationElement.wrapPolymorphicInput(
        (skir.PolymorphicControl.defaultInstance.toMutable()
              ..control = _generatedControl(
                skir.BindingRef(
                  bindingId: configuredValueBindingId,
                  path: editorRootPath,
                ),
              ))
            .toFrozen(),
      ),
      header: null,
    );
  }

  /// The field of a record that holds nothing else, which then shows as that one
  /// thing under the name of the record. A second label would only say how the
  /// record is made.
  String? _onlyField(
    skir.TypeSelection? selection,
    PortablePresentationScope scope,
  ) {
    final catalog = scope.catalog;
    if (selection == null || catalog == null) return null;
    final value = scope.bindings[configuredValueBindingId]?.value;
    if (value?.authoredPayload is! skir.DataValue_recordWrapper) return null;
    final fields = catalog.fields(selection);
    return fields.length == 1 ? fields.single.template.key : null;
  }

  /// The presentation of the type with kinds declared at [reference], for a
  /// value of any of them. It comes before that of the kind itself, because it
  /// is what offers the other kinds and what works for all of them. It hands
  /// the value on to its kind, so within it the kind's own presentation is
  /// next.
  /// [nested] has the value at [reference] as its configured value.
  skir.PresentationMaterial? _openTypeMaterial(
    skir.BindingRef reference,
    PortablePresentationScope scope,
    PortablePresentationScope nested,
  ) {
    final catalog = scope.catalog;
    final declared = scope.expectedType(reference).withoutNullableWrappers;
    if (catalog == null || declared is! skir.TypeUse_namedWrapper) return null;
    if (!catalog.hasKinds(declared.value.definition)) return null;
    final material = _inspectorMaterial(
      catalog,
      selectionOfUse(declared.value),
    );
    return material == null || nested.isPresentedBy(material.provider)
        ? null
        : material;
  }

  skir.PresentationMaterial? _inspectorMaterial(
    CheckedEditorCatalog catalog,
    skir.TypeSelection selection,
  ) => switch (catalog.selectPresentation(
    selection,
    skir.PresentationRole.inspector,
  )) {
    SelectedEditorPresentation(:final material) => material,
    _ => null,
  };

  Widget _renderDefaultPresentation(
    skir.DefaultPresentationElement element,
    PortablePresentationScope childScope,
  ) => selectDefault(element, childScope).render();

  /// The fields of [selection] no other part of its presentation shows, each
  /// with where its value is.
  Iterable<(String, skir.BindingRef)> _fieldsLeft(
    CheckedEditorCatalog catalog,
    skir.TypeSelection selection,
    PortableInspectorClaims claims,
    PortablePresentationScope scope,
  ) sync* {
    for (final field in catalog.fieldsInReadingOrder(selection)) {
      final name = field.template.key;
      if (claims.reservedFields.contains(name)) continue;
      final reference = skir.BindingRef(
        bindingId: configuredValueBindingId,
        path: skir.ValuePath(
          segments: [skir.PathSegment.createField(name: name)],
        ),
      );
      if (!scope.isLeftOut(reference)) yield (name, reference);
    }
  }

  /// Whether [item] shows the remaining fields while there are none, so it
  /// takes no room, nor the gap before it.
  bool _hasNothingLeft(
    skir.PresentationNode item,
    PortablePresentationScope scope,
  ) {
    final element = item.element;
    final catalog = scope.catalog;
    final selection = scope.configuredSelection;
    if (element is! skir.PresentationElement_remainingFieldsWrapper ||
        item.header != null ||
        catalog == null ||
        selection == null) {
      return false;
    }
    final claims = scope.withRemainderExclusions(
      scope.inspectorClaims(),
      element.value,
      item.nodeId,
    );
    return claims.problems.isEmpty &&
        _renderInheritedInspector(scope, claims) == null &&
        _fieldsLeft(catalog, selection, claims, scope).isEmpty;
  }

  Widget _renderRemainingFields(
    BuildContext context,
    skir.RemainingFieldsElement element,
    PortablePresentationScope childScope,
  ) {
    final checked = childScope.catalog;
    final configured = childScope.bindings[configuredValueBindingId];
    if (checked == null || configured == null) {
      return _diagnostic("The remaining fields are unavailable");
    }
    final selection = childScope.configuredSelection;
    if (selection == null) {
      return _diagnostic("The remaining field type is unavailable");
    }
    final claims = childScope.withRemainderExclusions(
      childScope.inspectorClaims(),
      element,
      node.nodeId,
    );
    if (claims.problems.isNotEmpty) {
      return _diagnostic(claims.problems.values.first);
    }
    final inherited = _renderInheritedInspector(childScope, claims);
    if (inherited != null) return inherited;
    final children = <Widget>[];
    final numbers = <Widget>[];
    void placeNumbers() {
      if (numbers.isEmpty) return;
      children.add(
        numbers.length == 1
            ? numbers.single
            : _NumbersBeside(children: [...numbers]),
      );
      numbers.clear();
    }

    for (final (field, reference) in _fieldsLeft(
      checked,
      selection,
      claims,
      childScope,
    )) {
      final small = childScope.isPlainNumber(reference);
      if (!small) placeNumbers();
      (small ? numbers : children).add(
        PortablePresentationNodeRenderer(
          key: ValueKey("${node.nodeId}.$field"),
          node: skir.PresentationNode(
            nodeId: "${node.nodeId}.$field.control",
            properties: skir.PresentationProperties.defaultInstance,
            element: skir.PresentationElement.createDefaultPresentation(
              control: _generatedControl(reference),
              presentationId: null,
            ),
            header: null,
          ),
          scope: childScope,
        ),
      );
    }
    placeNumbers();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: context.spacing.space4,
      children: children,
    );
  }

  skir.TypeSelection? _selectionFor(
    skir.BindingRef reference,
    PortablePresentationScope childScope,
  ) {
    final actual = childScope.read(reference)?.authoredActualType;
    if (actual != null) return selectionOfUse(actual);
    final expected = childScope.expectedType(reference).withoutNullableWrappers;
    return switch (expected) {
      skir.TypeUse_namedWrapper(:final value) => selectionOfUse(value),
      _ => null,
    };
  }

  skir.TypeUse? _typeUseForSelection(
    CheckedEditorCatalog? catalog,
    skir.TypeSelection? selection,
  ) => switch (selection) {
    final selection? => switch (catalog?.completeUse(selection)) {
      final value? => skir.TypeUse.wrapNamed(value),
      null => null,
    },
    null => null,
  };

  skir.PresentationElement? _defaultElement(
    skir.TypeUse? declared,
    skir.BoundControl control,
    PortablePresentationScope childScope,
  ) {
    final reference = control.binding;
    final type = declared.withoutNullableWrappers;
    if (declared is skir.TypeUse_nullableWrapper) {
      final nested = _defaultElement(
        declared.value.value,
        _generatedControl(reference),
        childScope,
      );
      return skir.PresentationElement.wrapNullableInput(
        skir.NullableControl(
          control: control,
          emptyText: null,
          clearLabel: null,
          valuePresentation: nested == null
              ? null
              : skir.PresentationNode(
                  nodeId: "${node.nodeId}.nullable",
                  properties: skir.PresentationProperties.defaultInstance,
                  element: nested,
                  header: null,
                ),
        ),
      );
    }
    if (type case skir.TypeUse_scalarWrapper(:final value)) {
      return _scalarDefaultElement(value, control);
    }
    if (type case skir.TypeUse_namedWrapper(:final value)) {
      final catalog = childScope.catalog;
      final representation = catalog
          ?.published(value.definition)
          ?.definition
          .representation;
      final selection = selectionOfUse(value);
      // Generated controls declare the applied element types of [value]; a
      // type the catalog cannot apply stays unknown.
      skir.BindingDeclaration declared(String id, skir.TypeTemplate? element) =>
          skir.BindingDeclaration(
            id: skir.ExpressionBindingId(value: id),
            type: switch (element == null
                ? null
                : catalog?.applyTemplate(element, selection)) {
              final use? => use.portableTemplate,
              null => skir.TypeTemplate.unknown,
            },
          );
      if (catalog?.enumCases(value.definition) != null) {
        return skir.PresentationElement.wrapEnumInput(
          (skir.EnumControl.defaultInstance.toMutable()..control = control)
              .toFrozen(),
        );
      }
      // A color is stored as a number nobody can read.
      if (value.definition == expressionColorUse.definition) {
        return skir.PresentationElement.wrapColorInput(
          (skir.ColorControl.defaultInstance.toMutable()
                ..control = control
                ..includeAlpha = true)
              .toFrozen(),
        );
      }
      return switch (representation) {
        // It has one value only, which is what it is called.
        skir.RepresentationTemplate_scalarWrapper(
          value: skir.ScalarRepresentationTemplate(kind: skir.ScalarKind.unit),
        ) =>
          _fixedValue(catalog!.typeUseName(type), control, childScope),
        skir.RepresentationTemplate_scalarWrapper(:final value) =>
          _scalarDefaultElement(value.kind, control),
        skir.RepresentationTemplate_recordWrapper() =>
          skir.PresentationElement.wrapRecordInput(
            skir.RecordControl(
              control: control,
              appearance: null,
              content: null,
              fieldPresentation: skir.PresentationNode(
                nodeId: "${node.nodeId}.fields",
                properties: skir.PresentationProperties.defaultInstance,
                element: skir.PresentationElement.wrapScopedBinding(
                  skir.ScopedBindingElement(
                    binding: reference,
                    scopeBinding: skir.BindingDeclaration(
                      id: configuredValueBindingId,
                      type: skir.TypeUse.wrapNamed(value).portableTemplate,
                    ),
                    child: skir.PresentationNode(
                      nodeId: "${node.nodeId}.remainingFields",
                      properties: skir.PresentationProperties.defaultInstance,
                      element: skir.PresentationElement.wrapRemainingFields(
                        skir.RemainingFieldsElement(
                          excluded: const [],
                          excludedParts: const [],
                        ),
                      ),
                      header: null,
                    ),
                  ),
                ),
                header: null,
              ),
            ),
          ),
        skir.RepresentationTemplate_sequenceWrapper(:final value) =>
          value.kind == skir.CollectionKind.set_
              ? skir.PresentationElement.wrapSetInput(
                  skir.SetControl(
                    control: control,
                    appearance: null,
                    content: null,
                    itemPresentation: null,
                    allowAdd: true,
                    allowRemove: true,
                    itemBinding: declared("generated_item", value.item),
                  ),
                )
              : skir.PresentationElement.wrapListInput(
                  skir.ListControl(
                    control: control,
                    appearance: null,
                    content: null,
                    itemPresentation: null,
                    allowAdd: true,
                    allowRemove: true,
                    allowReorder: true,
                    itemBinding: declared("generated_item", value.item),
                    indexBinding: skir.BindingDeclaration(
                      id: skir.ExpressionBindingId(value: "generated_index"),
                      type: skir.TypeTemplate.wrapScalar(
                        skir.ScalarKind.createInteger(
                          width: skir.IntegerWidth.signedThirtyTwo,
                        ),
                      ),
                    ),
                  ),
                ),
        skir.RepresentationTemplate_mappingWrapper(:final value) =>
          skir.PresentationElement.wrapMapInput(
            skir.MapControl(
              control: control,
              appearance: null,
              content: null,
              keyPresentation: null,
              valuePresentation: null,
              allowAdd: true,
              allowRemove: true,
              keyBinding: declared("generated_key", value.key),
              valueBinding: declared("generated_value", value.value),
            ),
          ),
        skir.RepresentationTemplate_linkWrapper() =>
          skir.PresentationElement.wrapLinkInput(
            skir.LinkControl(
              control: control,
              appearance: null,
              content: null,
              inputAppearance: null,
              inputContent: null,
              popup: null,
              allowReorder: true,
              candidatePolicy: null,
              rejectionDisplay: skir.LinkRejectionDisplay.disabled,
              sourceId: null,
            ),
          ),
        _ => null,
      };
    }
    return null;
  }

  /// What a field without anything to choose says, such as the name of the only
  /// value it can have. Without a label it stands below the choice that picked
  /// it, where it would say the same twice.
  skir.PresentationElement _fixedValue(
    String said,
    skir.BoundControl control,
    PortablePresentationScope scope,
  ) => skir.PresentationElement.wrapRecordInput(
    skir.RecordControl(
      control: control,
      appearance: null,
      content: null,
      fieldPresentation: skir.PresentationNode(
        nodeId: "${node.nodeId}.fixed",
        properties: skir.PresentationProperties.defaultInstance,
        element: skir.PresentationElement.wrapText(
          (skir.TextContent.defaultInstance.toMutable()
                ..value = skir.ExpressionNode.wrapLiteral(
                  skir.DataValue.wrapStringValue(
                    scope.associationFor(control).label == null ? "" : said,
                  ),
                ))
              .toFrozen(),
        ),
        header: null,
      ),
    ),
  );

  skir.PresentationElement? _scalarDefaultElement(
    skir.ScalarKind kind,
    skir.BoundControl control,
  ) {
    return switch (kind) {
      skir.ScalarKind.boolean => skir.PresentationElement.wrapToggleInput(
        (skir.ToggleControl.defaultInstance.toMutable()..control = control)
            .toFrozen(),
      ),
      skir.ScalarKind.text => skir.PresentationElement.wrapTextInput(
        (skir.TextControl.defaultInstance.toMutable()..control = control)
            .toFrozen(),
      ),
      skir.ScalarKind_integerWrapper() ||
      skir.ScalarKind_floatWrapper() ||
      skir.ScalarKind.decimal => skir.PresentationElement.wrapNumericInput(
        (skir.NumericControl.defaultInstance.toMutable()..control = control)
            .toFrozen(),
      ),
      skir.ScalarKind.timestamp => skir.PresentationElement.wrapDateTimeInput(
        (skir.DateTimeControl.defaultInstance.toMutable()
              ..control = control
              ..includeDate = true
              ..includeTime = true)
            .toFrozen(),
      ),
      skir.ScalarKind.duration => skir.PresentationElement.wrapDurationInput(
        (skir.DurationControl.defaultInstance.toMutable()..control = control)
            .toFrozen(),
      ),
      skir.ScalarKind.bytes => skir.PresentationElement.wrapBytesInput(
        (skir.BytesControl.defaultInstance.toMutable()..control = control)
            .toFrozen(),
      ),
      skir.ScalarKind.type => skir.PresentationElement.wrapTypeInput(
        skir.TypeControl(control: control),
      ),
      _ => null,
    };
  }
}

/// Stands for the choice of a kind the panel draws itself, so that it is not
/// drawn again within that choice.
final _kindChoiceId = skir.PresentationId(
  namespace: "panel",
  name: "kind_choice",
);

skir.BoundControl _generatedControl(skir.BindingRef reference) =>
    skir.BoundControl(
      binding: reference,
      label: null,
      description: null,
      prefix: null,
      semanticLabel: null,
    );

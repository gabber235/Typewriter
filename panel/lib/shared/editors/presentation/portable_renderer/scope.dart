part of "../portable_presentation_renderer.dart";

typedef PortableSlotBuilder = Widget Function(PortablePresentationScope scope);

/// Immutable lexical rendering context. Copies borrow the host, query observer
/// and operation results while carrying bindings, authored field claims and
/// recursion guards into descendants. Copying a scope creates no disposal duty.
///
/// Read only and enabled restrictions accumulate through the helper methods.
/// Projected writers preserve edits through aliases and named payload views;
/// an expression value alone does not establish an editable source location.
@Freezed(map: FreezedMapOptions.none, when: FreezedWhenOptions.none)
abstract class PortablePresentationScope with _$PortablePresentationScope {
  factory PortablePresentationScope({
    required Map<skir.ExpressionBindingId, PortableExpressionBinding> bindings,
    required skir.EvaluationBudget budget,
    required PortableOperationResults operations,
    List<PortableAppearanceLayer> appearanceLayers = const [],
    Map<skir.ExpressionBindingId, AuthoredBindingAddress> authoredAliases =
        const {},
    AuthoredPresentationIndex? authoredIndex,
    AuthoredPresentationIndex? independentAuthoredIndex,
    List<PortableAuthoredPart> authoredParts = const [],
    PortableInspectorFrame? inspectorFrame,
    Set<ActiveInspectorLayout> activeInspectorLayouts = const {},
    Set<ActivePartPresentation> activeParts = const {},
    bool readOnly = false,
    bool enabled = true,
    Stream<skir.RealmPresentationSearchUpdate> Function(
      skir.RealmPresentationSearchRequest request,
    )?
    watchSearch,
    ValueChanged<String>? reportStatus,
    CheckedEditorCatalog? catalog,
    PortableExpressionQueries? queries,
    ResourceDiagnosticReader resourceDiagnostics = noResourceDiagnostics,
    skir.ResourceId? resource,
    String? searchHistoryNamespace,
    ValueChanged<skir.ResourceId>? openResource,
    skir.ResourceId? routedResource,
    skir.PresentationRole? role,
    skir.PresentationMaterial? material,
    skir.TypeSelection? materialSubject,
    Set<skir.PresentationId> initialPresentationIds = const {},
    Set<ActiveFieldPresentation> activeFieldPresentations = const {},
    skir.BoundControl? associatedControl,
    ResolvedFieldAssociation? fieldAssociation,
    Map<String, skir.PresentationNode> slots = const {},
    Map<String, PortableSlotBuilder> slotBuilders = const {},
    PortablePresentationHost? host,
    HostContext hostContext = HostContext.empty,
    Map<skir.ExpressionBindingId, PortableBindingSetter> projectedWriters =
        const {},
  }) => PortablePresentationScope._value(
    bindings: Map.unmodifiable(bindings),
    budget: budget,
    operations: operations,
    appearanceLayers: List.unmodifiable(appearanceLayers),
    authoredAliases: Map.unmodifiable(authoredAliases),
    authoredIndex: authoredIndex,
    independentAuthoredIndex: independentAuthoredIndex,
    authoredParts: List.unmodifiable(authoredParts),
    inspectorFrame: inspectorFrame,
    activeInspectorLayouts: Set.unmodifiable(activeInspectorLayouts),
    activeParts: Set.unmodifiable(activeParts),
    readOnly: readOnly,
    enabled: enabled,
    eventAvailability: const {},
    watchSearch: watchSearch,
    reportStatus: reportStatus,
    catalog: catalog,
    queries: queries,
    resourceDiagnostics: resourceDiagnostics,
    resource: resource,
    searchHistoryNamespace: searchHistoryNamespace,
    openResource: openResource,
    routedResource: routedResource,
    role: role,
    material: material,
    materialSubject: materialSubject,
    activePresentations: Set.unmodifiable({
      for (final presentation in initialPresentationIds)
        ActivePresentation(
          presentation: presentation,
          at:
              bindings[configuredValueBindingId]?.location ??
              bindings[configuredValueBindingId]?.savedAt,
        ),
    }),
    activeFieldPresentations: Set.unmodifiable(activeFieldPresentations),
    associatedControl: associatedControl,
    fieldAssociation: fieldAssociation,
    slots: Map.unmodifiable(slots),
    slotBuilders: Map.unmodifiable(slotBuilders),
    host: host,
    hostContext: hostContext,
    projectedWriters: Map.unmodifiable(projectedWriters),
  );

  const factory PortablePresentationScope._value({
    required Map<skir.ExpressionBindingId, PortableExpressionBinding> bindings,
    required skir.EvaluationBudget budget,
    required PortableOperationResults operations,
    required List<PortableAppearanceLayer> appearanceLayers,
    required Map<skir.ExpressionBindingId, AuthoredBindingAddress>
    authoredAliases,
    required AuthoredPresentationIndex? authoredIndex,
    required AuthoredPresentationIndex? independentAuthoredIndex,
    required List<PortableAuthoredPart> authoredParts,
    required PortableInspectorFrame? inspectorFrame,
    required Set<ActiveInspectorLayout> activeInspectorLayouts,
    required Set<ActivePartPresentation> activeParts,
    required bool readOnly,
    required bool enabled,

    /// What is known about the events the control of this scope sends. One that
    /// is missing was not answered yet.
    required Map<skir.DataValue, ActionAvailability> eventAvailability,
    required Stream<skir.RealmPresentationSearchUpdate> Function(
      skir.RealmPresentationSearchRequest request,
    )?
    watchSearch,
    required ValueChanged<String>? reportStatus,
    required CheckedEditorCatalog? catalog,
    required PortableExpressionQueries? queries,
    required ResourceDiagnosticReader resourceDiagnostics,
    required skir.ResourceId? resource,
    required String? searchHistoryNamespace,
    required ValueChanged<skir.ResourceId>? openResource,

    /// The resource open in the workspace, which resources layouts mark as
    /// routed.
    required skir.ResourceId? routedResource,
    required skir.PresentationRole? role,
    required skir.PresentationMaterial? material,

    /// The material's subject as delegation entered it. Its type arguments
    /// close the type templates of the material's declared bindings and calls.
    required skir.TypeSelection? materialSubject,
    required Set<ActivePresentation> activePresentations,
    required Set<ActiveFieldPresentation> activeFieldPresentations,
    required skir.BoundControl? associatedControl,
    required ResolvedFieldAssociation? fieldAssociation,
    required Map<String, skir.PresentationNode> slots,
    required Map<String, PortableSlotBuilder> slotBuilders,
    required PortablePresentationHost? host,

    /// Host values for the host inputs each material in this scope declares.
    required HostContext hostContext,
    required Map<skir.ExpressionBindingId, PortableBindingSetter>
    projectedWriters,
  }) = _PortablePresentationScope;
  const PortablePresentationScope._();

  PortablePresentationScope withAuthoredLayout(
    skir.PresentationNode layout, {
    bool startInspector = true,
  }) {
    final aliases = {
      for (final entry in bindings.entries)
        entry.key: entry.value.location == null
            ? authoredAliases[entry.key] ??
                  AuthoredBindingAddress.binding(entry.key, entry.value)
            : AuthoredBindingAddress.binding(entry.key, entry.value),
    };
    final sources = {
      for (final source
          in material?.dependencies.collections ??
              const <skir.PresentationCollectionDefinition>[])
        source.sourceId: source,
    };
    final parts = <PortableAuthoredPart>[];
    final independent = AuthoredPresentationIndex.build(
      layout,
      aliases,
      sources: sources,
      onPart: (node, part, lexicalAliases) {
        parts.add(
          PortableAuthoredPart(
            nodeId: node.nodeId,
            part: part,
            owner: lexicalAliases[configuredValueBindingId],
          ),
        );
        return false;
      },
    );
    final indexed = copyWith(
      authoredAliases: Map.unmodifiable(aliases),
      independentAuthoredIndex: independent,
      authoredParts: parts,
      authoredIndex: AuthoredPresentationIndex.build(
        layout,
        aliases,
        sources: sources,
      ),
    );
    return startInspector ? indexed.startInspectorLayout() : indexed;
  }

  PortablePresentationScope withAppearance(skir.InputAppearance appearance) =>
      copyWith(
        appearanceLayers: List.unmodifiable([
          ...appearanceLayers,
          PortableAppearanceLayer(
            appearance: appearance,
            bindings: bindings,
            budget: budget,
          ),
        ]),
      );

  List<PortableDiagnosticObservation> get diagnosticObservations => [
    for (final entry in bindings.entries)
      PortableDiagnosticObservation(
        target: entry.value.location == null
            ? PortableDiagnosticTarget.binding(
                skir.BindingRef(bindingId: entry.key, path: editorRootPath),
              )
            : PortableDiagnosticTarget.value(entry.value.location!),
        value: entry.value.value,
      ),
  ];

  PortableInvocationContext get invocation => PortableInvocationContext(
    bindings: bindings,
    catalogGeneration:
        (queries?.catalog ?? catalog ?? host?.document.catalog)
            ?.snapshot
            .generation ??
        (throw StateError("Portable invocation has no checked catalog")),
    queries: queries,
    resourceDiagnostics: resourceDiagnostics,
  );

  PortableExpressionResult evaluate(skir.ExpressionNode expression) =>
      PortableExpressionEvaluator.located(
        bindings,
        budget: budget,
        catalog: queries?.catalog ?? catalog ?? host?.document.catalog,
        queries: queries,
        subject: materialSubject,
      ).evaluate(expression);

  /// The type a declared binding has in this scope: its template closed over
  /// the material subject's type arguments.
  skir.TypeUse? declaredType(skir.TypeTemplate template) =>
      (queries?.catalog ?? catalog ?? host?.document.catalog)
          ?.declaredBindingType(template, materialSubject);

  PortablePresentationBindingSchema? _declaredSchema(
    skir.BindingDeclaration declaration,
  ) => switch (declaredType(declaration.type)) {
    final use? => CompletePortablePresentationBinding(use),
    null => null,
  };

  skir.DataValue? read(skir.BindingRef reference) {
    return host?.read(reference, context: invocation);
  }

  skir.ValueLocation? location(skir.BindingRef reference) {
    return host?.location(reference, context: invocation);
  }

  /// The fields that the place around the presentation already shows, or has no
  /// use for.
  Set<skir.ValueLocation> get _leftOut => {
    ?hostContext.titledField,
    ...hostContext.withheldFields,
  };

  /// Whether the value at [reference] is one of them.
  bool isLeftOut(skir.BindingRef reference) {
    final leftOut = _leftOut;
    if (leftOut.isEmpty) return false;
    final at = location(reference);
    return at != null && leftOut.contains(at);
  }

  /// Whether everything a person fills in within [node] is left out, so what
  /// is around it, such as a heading, goes too.
  bool leavesOut(skir.PresentationNode node) {
    if (node.sole.boundControl case final control?) {
      return isLeftOut(control.binding);
    }
    final leftOut = _leftOut;
    final record = authoredAliases[configuredValueBindingId];
    if (leftOut.isEmpty || record == null) return false;
    final names = {
      for (final at in leftOut)
        if (at.resource == resource)
          if (at.path.segments.singleOrNull case skir.PathSegment_fieldWrapper(
            :final value,
          ))
            value.name,
    };
    final fields = [
      for (final use in node.authoredBindingUses(authoredAliases))
        ?use.address.fieldBelow(record),
    ];
    return fields.isNotEmpty && fields.every(names.contains);
  }

  /// Translates a lexical alias back to the nearest document binding that owns
  /// its location. Reused binding IDs are global only when locations still match.
  skir.BindingRef? sourceReference(skir.BindingRef reference) {
    final document = host?.document;
    if (document == null) return null;
    final authored = authoredAliases.resolve(reference);
    if (authored?.root case AuthoredLocalRoot(:final binding)
        when document.bindings.containsKey(binding) &&
            authored!.path.every((step) => step is ExactAuthoredPathStep)) {
      return skir.BindingRef(
        bindingId: binding,
        path: skir.ValuePath(
          segments: [
            for (final step in authored.path)
              (step as ExactAuthoredPathStep).segment,
          ],
        ),
      );
    }
    final local = bindings[reference.bindingId]?.location;
    final documentBinding = document.bindings[reference.bindingId];
    // A selected presentation can reuse a document binding ID for a nested
    // value. Only an unchanged source location makes the lexical path global.
    if (documentBinding != null && local == documentBinding.location) {
      return reference;
    }
    if (local == null) return null;
    final targetSegments = [...local.path.segments, ...reference.path.segments];
    MapEntry<skir.ExpressionBindingId, PortablePresentationBinding>? owner;
    for (final candidate in document.bindings.entries) {
      final base = candidate.value.location;
      if (base == null || base.resource != local.resource) continue;
      if (!skir.ValuePath(segments: targetSegments).isAtOrBelow(base.path)) {
        continue;
      }
      final previous = owner?.value.location?.path.segments.length ?? -1;
      if (base.path.segments.length > previous) owner = candidate;
    }
    final base = owner?.value.location;
    if (owner == null || base == null) return null;
    return skir.BindingRef(
      bindingId: owner.key,
      path: skir.ValuePath(
        segments: targetSegments.skip(base.path.segments.length),
      ),
    );
  }

  Object? nativeSourceIdentity(skir.BindingRef reference) {
    final current = host;
    if (current is BoundPresentationHost) {
      final source = sourceReference(reference) ?? reference;
      return current.bindingOwner(source.bindingId)?.portableSourceLifetime ??
          current;
    }
    return current;
  }

  PortableDiagnosticTarget diagnosticTarget(skir.BindingRef reference) {
    final located = location(reference);
    if (located != null) return PortableDiagnosticTarget.value(located);
    return PortableDiagnosticTarget.binding(
      sourceReference(reference) ?? reference,
    );
  }

  skir.TypeUse? expectedType(skir.BindingRef reference) {
    return host?.expectedType(reference, context: invocation);
  }

  /// The position at [reference] in the resource or document value that holds
  /// it, so a Var above an alias still counts.
  PortablePosition? position(skir.BindingRef reference) {
    final checked = queries?.catalog ?? catalog ?? host?.document.catalog;
    if (checked == null) return null;
    if (location(reference) case final located?) {
      return _savedPosition(checked, located);
    }
    final source = sourceReference(reference);
    final binding = host?.document.bindings[source?.bindingId];
    return switch (binding?.schema) {
      CompletePortablePresentationBinding(:final use) => checked.positionIn(
        use,
        source!.path,
        binding!.value,
      ),
      _ => null,
    };
  }

  PortablePosition? _savedPosition(
    CheckedEditorCatalog checked,
    skir.ValueLocation at,
  ) {
    final record = queries?.authored?.resource(at.resource);
    return record == null
        ? null
        : checked.positionAt(
            record.configuration,
            at.path,
            skir.DataValue.createRecord(fields: record.fields),
          );
  }

  /// The position at [at] in a draft of the saved value that holds it.
  PortablePosition? _draftPosition(
    CheckedEditorCatalog checked,
    skir.ValueLocation at,
  ) {
    for (final binding
        in host?.document.bindings.values ??
            const <PortablePresentationBinding>[]) {
      final base = binding.savedAt;
      if (base == null || base.resource != at.resource) continue;
      if (!at.path.isAtOrBelow(base.path)) continue;
      if (binding.schema case CompletePortablePresentationBinding(:final use)) {
        return checked.positionIn(
          use,
          skir.ValuePath(
            segments: at.path.segments.skip(base.path.segments.length),
          ),
          binding.value,
        );
      }
    }
    return null;
  }

  /// Whether the field [event] asks a server to fill takes what it would give.
  /// The presentation of an open type also shows a field of one kind alone,
  /// which takes no other. A field whose type is not known here counts as one
  /// that does, since the Realm judges it anyway.
  bool _takesFill(skir.DataValue event) {
    final into = event.destination;
    final given = event.filledType;
    final checked = queries?.catalog ?? catalog;
    if (into == null || given == null || checked == null) return true;
    final position =
        _savedPosition(checked, into) ?? _draftPosition(checked, into);
    final declared = position?.declared;
    if (declared == null || checked.isReadableAs(given, declared)) return true;
    final plain = switch (declared.withoutNullableWrappers) {
      skir.TypeUse_namedWrapper(:final value)
          when value.definition == skir.varDefinition =>
        value.arguments.first,
      _ => null,
    };
    return plain != null && checked.isReadableAs(given, plain);
  }

  skir.TypeUse? expectedPayloadType(skir.BindingRef reference) {
    final expected = expectedType(reference);
    final unwrapped = expected.withoutNullableWrappers;
    if (unwrapped case skir.TypeUse_namedWrapper(:final value)) {
      final representation = catalog
          ?.published(value.definition)
          ?.definition
          .representation;
      if (representation case skir.RepresentationTemplate_scalarWrapper(
        :final value,
      )) {
        return skir.TypeUse.wrapScalar(value.kind);
      }
    }
    return unwrapped;
  }

  void write(skir.BindingRef reference, skir.DataValue value) {
    if (!enabled || readOnly || host == null) return;
    final address = diagnosticTarget(reference);
    unawaited(
      operations.run(
        key: PortableOperationKey.write(address),
        input: PortableDiagnosticObservation(
          target: address,
          value: read(reference),
        ),
        operation: () => apply(reference, value),
      ),
    );
  }

  Future<PortablePresentationWriteResult> apply(
    skir.BindingRef reference,
    skir.DataValue value, {
    Iterable<skir.ValueLocation> reads = const [],
  }) async {
    final target = host;
    if (!enabled || readOnly || target == null) {
      return PortablePresentationWriteResult.rejected([
        PortablePresentationDiagnostic(
          code: "read_only",
          message: "This presentation is read only",
          severity: skir.DiagnosticSeverity.error,
          targets: [diagnosticTarget(reference)],
        ),
      ]);
    }
    final writer = projectedWriters[reference.bindingId];
    return writer == null
        ? target.write(
            reference,
            value,
            context: invocation.withExpressionReads(reads),
          )
        : await writer(reference, value, reads: reads);
  }

  void writePayload(skir.BindingRef reference, skir.DataValue payload) {
    final current = read(reference);
    final actual = switch (expectedType(reference).withoutNullableWrappers) {
      skir.TypeUse_namedWrapper(:final value) => value,
      _ => null,
    };
    write(
      reference,
      current is skir.DataValue_namedWrapper
          ? current.preservingNamedIdentity(payload)
          : actual == null
          ? payload
          : skir.DataValue.createNamed(actualType: actual, payload: payload),
    );
  }

  skir.EditorAction sourceAction(skir.EditorAction action) {
    if (action is! skir.EditorAction_localWrapper) return action;
    final local = action.value;
    return skir.EditorAction.wrapLocal(switch (local) {
      skir.LocalEditorAction_setValueWrapper(:final value) =>
        skir.LocalEditorAction.wrapSetValue(
          (value.toMutable()
                ..target = sourceReference(value.target) ?? value.target)
              .toFrozen(),
        ),
      skir.LocalEditorAction_insertListItemWrapper(:final value) =>
        skir.LocalEditorAction.wrapInsertListItem(
          (value.toMutable()
                ..target = sourceReference(value.target) ?? value.target)
              .toFrozen(),
        ),
      skir.LocalEditorAction_appendListItemWrapper(:final value) =>
        skir.LocalEditorAction.wrapAppendListItem(
          (value.toMutable()
                ..target = sourceReference(value.target) ?? value.target)
              .toFrozen(),
        ),
      skir.LocalEditorAction_removeListItemWrapper(:final value) =>
        skir.LocalEditorAction.wrapRemoveListItem(
          (value.toMutable()
                ..target = sourceReference(value.target) ?? value.target)
              .toFrozen(),
        ),
      skir.LocalEditorAction_duplicateListItemWrapper(:final value) =>
        skir.LocalEditorAction.wrapDuplicateListItem(
          (value.toMutable()
                ..target = sourceReference(value.target) ?? value.target)
              .toFrozen(),
        ),
      skir.LocalEditorAction_moveListItemWrapper(:final value) =>
        skir.LocalEditorAction.wrapMoveListItem(
          (value.toMutable()
                ..target = sourceReference(value.target) ?? value.target)
              .toFrozen(),
        ),
      skir.LocalEditorAction_insertMapRowWrapper(:final value) =>
        skir.LocalEditorAction.wrapInsertMapRow(
          (value.toMutable()
                ..target = sourceReference(value.target) ?? value.target)
              .toFrozen(),
        ),
      skir.LocalEditorAction_updateMapRowWrapper(:final value) =>
        skir.LocalEditorAction.wrapUpdateMapRow(
          (value.toMutable()
                ..target = sourceReference(value.target) ?? value.target)
              .toFrozen(),
        ),
      skir.LocalEditorAction_removeMapRowWrapper(:final value) =>
        skir.LocalEditorAction.wrapRemoveMapRow(
          (value.toMutable()
                ..target = sourceReference(value.target) ?? value.target)
              .toFrozen(),
        ),
      skir.LocalEditorAction_chooseFormWrapper(:final value) =>
        skir.LocalEditorAction.wrapChooseForm(
          (value.toMutable()
                ..target = sourceReference(value.target) ?? value.target)
              .toFrozen(),
        ),
      _ => local,
    });
  }

  bool get canExecuteAction => enabled && !readOnly && host != null;

  bool canExecuteActionFor(skir.EditorAction action) =>
      action is skir.EditorAction_navigateWrapper
      ? enabled && host?.capabilities.resourceAction != null
      : action is skir.EditorAction_emitWrapper
      ? enabled && unavailableReasonOf(action) == null
      : canExecuteAction && unavailableReasonOf(action) == null;

  /// Why [action] cannot run now, for an action whose control stays visible
  /// and says so. Null for one that can run or that gives no reason.
  String? unavailableReasonOf(skir.EditorAction action) {
    if (action case skir.EditorAction_localWrapper(
      value: skir.LocalEditorAction_setValueWrapper(:final value),
    )) {
      if (evaluate(value.value) is! PortableExpressionUnavailable) return null;
      return _readsTarget(value.value)
          ? "Choose a player first"
          : "The value to use is missing";
    }
    if (action is! skir.EditorAction_emitWrapper) return null;
    final capabilities = host?.capabilities;
    if (capabilities?.emitEvent == null || capabilities?.watchEvent == null) {
      return "No game server can be reached from here";
    }
    return switch (action.value.read(evaluate)) {
      PortableEventReady(:final event)
          when readOnly && event.destination != null =>
        readOnlyDestination,
      PortableEventReady(:final event) when !_takesFill(event) =>
        "This field takes another kind of value",
      PortableEventReady(:final event) => switch (eventAvailability[event]) {
        ActionAvailable() => null,
        ActionUnavailable(:final reason) => reason,
        ActionChecking() || null => "Checking whether this can be done",
      },
      PortableEventMissing(:final field) when _readsTarget(field.value) =>
        "Choose a player first",
      PortableEventMissing(:final field) => field.missingReason,
    };
  }

  /// Whether [expression] reads the chosen player while nobody is chosen.
  bool _readsTarget(skir.ExpressionNode expression) => switch (expression) {
    skir.ExpressionNode_callWrapper(:final value) => value.arguments.any(
      _readsTarget,
    ),
    skir.ExpressionNode_inputWrapper(:final value) =>
      hostContext.targetProtagonist == null && _isTarget(value.binding),
    _ => false,
  };

  bool _isTarget(skir.ExpressionBindingId binding) =>
      (material?.dependencies.contextInputs ??
              const <skir.PresentationContextInput>[])
          .any(
            (input) =>
                input.binding.id == binding &&
                switch (input.source) {
                  skir.PresentationContextSource_hostWrapper(:final value) =>
                    value == skir.HostContextInput.targetProtagonist ||
                        value == skir.HostContextInput.targetName,
                  _ => false,
                },
          );

  PortablePresentationScope withReadOnly(bool value) =>
      copyWith(readOnly: readOnly || value);

  PortablePresentationScope withEnabled(bool value) =>
      copyWith(enabled: enabled && value);

  // Collection replacements allocate owned values because generated copyWith
  // enters the private Freezed value constructor directly.

  /// The appearance of a resource in this scope's authoring observation.
  skir.ResourceAppearance? _appearanceOf(skir.ResourceId resource) {
    final catalog = queries?.catalog ?? this.catalog;
    final record = queries?.authored?.resource(resource);
    return catalog == null || record == null
        ? null
        : catalog.appearanceOf(record);
  }

  /// Rebinds [reference] as the configured value, keeping the declared type
  /// of its source: the configured value is the subject of the material
  /// delegation enters next.
  PortablePresentationScope? withConfiguredValue(skir.BindingRef reference) =>
      _rebind(reference, configuredValueBindingId, null);

  /// Binds an invocation argument to the invoked material's [input]. The
  /// argument keeps the declared type of its source.
  PortablePresentationScope? withArgument(
    skir.BindingRef reference,
    skir.ExpressionBindingId input,
  ) => _rebind(reference, input, null);

  /// Binds [declaration] to the value at [reference], keeping its location and
  /// projected writer so edits reach the source. Its type comes from the wire.
  /// An unavailable source returns null rather than inventing an editable value.
  PortablePresentationScope? withBinding(
    skir.BindingRef reference,
    skir.BindingDeclaration declaration,
  ) => _rebind(reference, declaration.id, _declaredSchema(declaration));

  PortablePresentationScope? _rebind(
    skir.BindingRef reference,
    skir.ExpressionBindingId id,
    PortablePresentationBindingSchema? declared,
  ) {
    final source = bindings[reference.bindingId];
    if (source == null) return null;
    final resolved = reference.path.segments.isEmpty
        ? PortablePathValue(source.value)
        : source.value.readAt(reference.path);
    final value = switch (resolved) {
      PortablePathValue(:final value) => value,
      // A field without a default that is left out is one to fill in.
      _ when expectedType(reference) != null => skir.DataValue.unfilled,
      _ => null,
    };
    if (value == null) return null;
    skir.ValueLocation? below(skir.ValueLocation? base) => base == null
        ? null
        : skir.ValueLocation(
            resource: base.resource,
            path: skir.ValuePath(
              segments: [...base.path.segments, ...reference.path.segments],
            ),
          );
    final location = below(source.location);
    final originalWriter = projectedWriters[reference.bindingId];
    final nextWriters = {...projectedWriters}..remove(id);
    if (originalWriter != null || source.location == null) {
      nextWriters[id] =
          (
            nestedReference,
            replacement, {
            reads = const <skir.ValueLocation>[],
          }) {
            final original = skir.BindingRef(
              bindingId: reference.bindingId,
              path: skir.ValuePath(
                segments: [
                  ...reference.path.segments,
                  ...nestedReference.path.segments,
                ],
              ),
            );
            return originalWriter == null
                ? apply(original, replacement, reads: reads)
                : originalWriter(original, replacement, reads: reads);
          };
    }
    return copyWith(
      bindings: {
        ...(id == configuredValueBindingId
            ? bindings.withSubjectAt(location, _appearanceOf)
            : bindings),
        id: PortableExpressionBinding(
          value: value,
          location: location,
          savedAt: below(source.savedAt),
          schema:
              declared ??
              (reference.path.segments.isEmpty
                  ? source.schema
                  : _declaredSchemaAt(source.schema, reference.path) ??
                        switch (expectedType(reference)) {
                          final use? => CompletePortablePresentationBinding(
                            use,
                          ),
                          null => null,
                        }),
        ),
      },
      projectedWriters: nextWriters,
      authoredAliases: {
        ...authoredAliases,
        id:
            authoredAliases.resolve(reference) ??
            AuthoredBindingAddress.binding(
              id,
              PortableExpressionBinding(value: value, location: location),
            ),
      },
    );
  }

  /// The declared type at [path] below a binding declared as [schema]; a
  /// projection of a declared type, never an inference from expressions.
  PortablePresentationBindingSchema? _declaredSchemaAt(
    PortablePresentationBindingSchema? schema,
    skir.ValuePath path,
  ) {
    final checked = queries?.catalog ?? catalog ?? host?.document.catalog;
    final named = switch (schema) {
      CompletePortablePresentationBinding(:final use) => checked?.namedUse(use),
      _ => null,
    };
    if (checked == null || named == null) return null;
    return switch (checked.valueTypeAt(selectionOfUse(named), path)) {
      final use? => CompletePortablePresentationBinding(use),
      null => null,
    };
  }

  /// Binds [declaration] to [value], a value the presentation introduces
  /// rather than one read from an authored location ([withBinding] keeps
  /// those editable). Its type comes from the wire, closed over the material
  /// subject's type arguments.
  PortablePresentationScope declare(
    skir.BindingDeclaration declaration,
    skir.DataValue value, {
    String? authoredOrigin,
  }) => copyWith(
    bindings: Map.unmodifiable({
      ...bindings,
      declaration.id: PortableExpressionBinding(
        value: value,
        schema: _declaredSchema(declaration),
      ),
    }),
    authoredAliases: Map.unmodifiable({
      ...authoredAliases,
      declaration.id: AuthoredBindingAddress(
        root: AuthoredBindingRoot.local(declaration.id, origin: authoredOrigin),
        path: const [],
      ),
    }),
  );

  PortablePresentationScope withSlotBuilders(
    Map<String, PortableSlotBuilder> values,
  ) => copyWith(slotBuilders: {...slotBuilders, ...values});

  PortablePresentationScope withActivePresentation(
    skir.PresentationId presentation,
  ) => copyWith(
    activePresentations: {
      ...activePresentations,
      ActivePresentation(presentation: presentation, at: _configuredLocation),
    },
  );

  /// Whether the switch of the value at [reference] already stands around what
  /// is drawn now.
  bool isOpened(skir.BindingRef reference) =>
      activeFieldPresentations.contains(_opened(reference));

  /// The scope inside the switch of the value at [reference], which has its
  /// name as well.
  PortablePresentationScope withOpened(skir.BindingRef reference) => copyWith(
    activeFieldPresentations: {...activeFieldPresentations, _opened(reference)},
  );

  ActiveFieldPresentation _opened(skir.BindingRef reference) =>
      ActiveFieldPresentation.opened(location(reference) ?? reference);

  /// Whether [presentation] already shows the configured value, so showing it
  /// again would never end. One value inside another may use the presentation
  /// of the outer one, as an item in a container does: values are finite.
  /// Without a location the two cannot be told apart, so it counts as the same
  /// value.
  bool isPresentedBy(skir.PresentationId presentation) {
    final here = _configuredLocation;
    return activePresentations.any(
      (active) =>
          active.presentation == presentation &&
          (here == null || active.at == null || active.at == here),
    );
  }

  skir.ValueLocation? get _configuredLocation =>
      bindings[configuredValueBindingId]?.location ??
      bindings[configuredValueBindingId]?.savedAt;

  PortablePresentationScope withMaterial(skir.PresentationMaterial value) =>
      withMaterialContext(value).withAuthoredLayout(value.layout);

  PortablePresentationScope withMaterialContext(
    skir.PresentationMaterial value,
  ) => copyWith(
    material: value,
    materialSubject: configuredSelection,
    bindings: bindings.withContextImports(
      catalog: queries?.catalog ?? catalog!,
      imports: value.dependencies.contextInputs,
      host: hostContext,
    ),
  );

  /// Starts a resource presentation with its own subject and authored bindings.
  /// The caller's observation and declared context inputs remain shared.
  PortablePresentationScope forResourcePresentation(
    PortableResourceProjection projected,
    SelectedEditorPresentation selected,
  ) => forResource(projected, selected).withMaterial(selected.material);

  /// The scope of [projected] itself, before any presentation of it.
  PortablePresentationScope forResource(
    PortableResourceProjection projected, [
    SelectedEditorPresentation? selected,
  ]) {
    final location = skir.ValueLocation(
      resource: projected.resource,
      path: editorRootPath,
    );
    return PortablePresentationScope(
      bindings: {
        for (final input
            in selected?.material.dependencies.contextInputs ??
                const <skir.PresentationContextInput>[])
          input.binding.id: ?bindings[input.binding.id],
        presentationSubjectIdentifierBindingId: projected.resource
            .toExpressionBinding(),
        presentationSubjectAppearanceBindingId: projected.appearance
            .toExpressionBinding(),
        configuredValueBindingId: PortableExpressionBinding(
          value: projected.value,
          schema: switch (catalog?.completeUse(projected.configuration)) {
            final value? => CompletePortablePresentationBinding(
              skir.TypeUse.wrapNamed(value),
            ),
            null => PartialPortablePresentationBinding(projected.configuration),
          },
          location: location,
        ),
      },
      budget: budget,
      appearanceLayers: appearanceLayers,
      readOnly: readOnly,
      enabled: enabled,
      operations: operations,
      watchSearch: watchSearch,
      reportStatus: reportStatus,
      catalog: catalog,
      queries: queries,
      resourceDiagnostics: resourceDiagnostics,
      resource: projected.resource,
      searchHistoryNamespace: searchHistoryNamespace,
      role: selected?.resolvedRole,
      initialPresentationIds: {?selected?.material.provider},
      openResource: openResource,
      routedResource: this.routedResource,
      host: host,
      hostContext: hostContext,
    );
  }
}

extension _PortableBackendSourceLifetime on Listenable {
  Object get portableSourceLifetime => switch (this) {
    ValueEditing(:final workspace, :final groupId) => (workspace, groupId),
    MultiEditOwner(:final owners) => EqualUnmodifiableListView([
      for (final owner in owners) owner.portableSourceLifetime,
    ]),
    _ => this,
  };
}

extension _PortableNamedIdentity on skir.DataValue? {
  skir.DataValue preservingNamedIdentity(skir.DataValue payload) {
    final current = this;
    if (current is! skir.DataValue_namedWrapper) return payload;
    return skir.DataValue.createNamed(
      actualType: current.value.actualType,
      payload: current.value.payload.preservingNamedIdentity(payload),
    );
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

/// The subject identifier and appearance bindings of a resource presentation.
/// Both follow the configured value: they name the resource whose root it is,
/// and are absent below a resource root.
extension _PresentationSubjectBindings
    on Map<skir.ExpressionBindingId, PortableExpressionBinding> {
  Map<skir.ExpressionBindingId, PortableExpressionBinding> withSubjectAt(
    skir.ValueLocation? location,
    skir.ResourceAppearance? Function(skir.ResourceId) appearanceOf,
  ) {
    final subject = switch (location) {
      final value? when value.path.segments.isEmpty => value.resource,
      _ => null,
    };
    final previous = this[presentationSubjectIdentifierBindingId]?.value;
    final kept = this[presentationSubjectAppearanceBindingId];
    final appearance = subject == null
        ? null
        : previous == subject.toExpressionValue() && kept != null
        ? kept
        : appearanceOf(subject)?.toExpressionBinding();
    return {
      for (final entry in entries)
        if (entry.key != presentationSubjectIdentifierBindingId &&
            entry.key != presentationSubjectAppearanceBindingId)
          entry.key: entry.value,
      if (subject != null)
        presentationSubjectIdentifierBindingId: subject.toExpressionBinding(),
      presentationSubjectAppearanceBindingId: ?appearance,
    };
  }
}

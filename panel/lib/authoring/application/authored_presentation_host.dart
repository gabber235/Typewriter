import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "authored_presentation_actions.dart";
part "authored_presentation_collections.dart";
part "authored_presentation_formulas.dart";
part "authored_presentation_links.dart";
part "authored_presentation_resources.dart";

/// Who answers for the formulas of an authored resource. Anything that is null
/// cannot be answered, and the formulas do without.
final class AuthoredFormulas {
  const AuthoredFormulas({
    this.complete,
    this.display,
    this.explain,
    this.prepareFixes,
    this.values,
  });

  /// The same answers, with [values] for what the formulas gave.
  AuthoredFormulas withValues(
    FormulaWatcher? Function(skir.ResourceId resource) values,
  ) => AuthoredFormulas(
    complete: complete,
    display: display,
    explain: explain,
    prepareFixes: prepareFixes,
    values: values,
  );

  /// Asks the Realm what a formula can read.
  final Future<skir.CompleteFormulaResponse> Function(
    skir.CompleteFormulaRequest request,
  )?
  complete;

  /// Asks the Realm how a saved formula reads now.
  final Future<skir.DisplayFormulaResponse> Function(
    skir.DisplayFormulaRequest request,
  )?
  display;

  /// Asks the Realm what the text of a formula means.
  final Future<skir.ExplainFormulaResponse> Function(
    skir.ExplainFormulaRequest request,
  )?
  explain;

  /// Asks the Realm for inputs that let a formula have its values for certain.
  final Future<skir.PrepareInputFixesResponse> Function(
    skir.PrepareInputFixesRequest request,
  )?
  prepareFixes;

  /// Finds what says what the formulas of a resource gave the player who is
  /// followed, or null when it did not run for them.
  final FormulaWatcher? Function(skir.ResourceId resource)? values;
}

/// What a host needs to show fields whose type the content decides.
final class AuthoredContentTypes {
  const AuthoredContentTypes({
    required this.known,
    required this.onShown,
    required this.describe,
  });

  /// What the Realm said the types mean.
  final ContentTypes known;

  /// Hears every resource shown whose content decides a type, the first time
  /// it is shown.
  final void Function(skir.ResourceId resource) onShown;

  /// Says a saved value the way a person reads it.
  final String Function(skir.DataValue value) describe;
}

/// Connects portable presentation behavior to one authored resource and its shared edit binding.
///
/// Display and collection projections read the current working document. Invocation
/// contexts retain the observation that produced an action, so expression reads can
/// become original expectations when the action stages a write. Preparation rechecks
/// availability after suspension and reports rejected writes as portable diagnostics.
///
/// The host owns view metadata and its disposed flag, while [RealmEditingBinding]
/// owns access to the shared edit group. Disposing this host prevents new presentation
/// work without saving, discarding, or closing that group.
final class AuthoredPresentationHost extends ChangeNotifier
    implements
        PortablePresentationHost,
        PortableCollectionMutationHost,
        PortableCollectionProjectionHost,
        PortableProjectedRowsHost,
        PortableReportedRowsHost,
        PortableLinkHost,
        PortableFormulaCompletionHost,
        PortableFormulaDisplayHost,
        PortableFormulaExplanationHost,
        PortableFormulaValuesHost,
        PortableFormulaFixHost,
        PortableCreatorTypesHost,
        PortableUndecidedValuesHost,
        PortableResourcesHost {
  AuthoredPresentationHost({
    required this.resource,
    required this._source,
    required this.material,
    required this.role,
    required this.budget,
    required this.capabilities,
    this.available = true,
    this.readOnly = false,
    this.prepareValue,
    this.readCollection,
    this.formulas = const AuthoredFormulas(),
    this.edit,
    this.issues,
  });

  final skir.ResourceId resource;
  AuthoringDocument _source;
  ({AuthoringDocument from, ContentTypes types, AuthoringDocument to})? _known;

  /// The working document, read with the types the Realm said its content
  /// decides.
  AuthoringDocument get authored {
    final document = edit?.document ?? _source;
    final types = contentTypes?.known;
    if (types == null) return document;
    if (_known case final known?
        when identical(known.from, document) && identical(known.types, types)) {
      return known.to;
    }
    final known = document.withContentTypes(types);
    _known = (from: document, types: types, to: known);
    return known;
  }

  final skir.PresentationMaterial material;
  final skir.PresentationRole role;
  final skir.EvaluationBudget budget;
  @override
  PortablePresentationCapabilities capabilities;
  bool available;
  @override
  bool readOnly;
  Future<skir.PreparedValue> Function(skir.ValuePreparationRequest request)?
  prepareValue;

  /// Asks the Realm for a range of a collection; null where no Realm answers.
  Future<skir.ReadCollectionResponse> Function(
    skir.ReadCollectionRequest request,
  )?
  readCollection;

  /// Who answers for the formulas of this resource.
  AuthoredFormulas formulas;

  /// Asks the Realm which types that creators made can be chosen; null where no
  /// Realm answers. Comes with [update].
  Future<skir.OfferTypesResponse> Function(skir.OfferTypesRequest request)?
  offerTypes;

  /// The types that content decides, or null where nobody asks for them. Comes
  /// with [update].
  AuthoredContentTypes? contentTypes;

  @override
  String describeValue(skir.DataValue value) =>
      contentTypes?.describe(value) ?? "Something is saved here";

  @override
  String? wordsFor(UndecidedType why) => switch (why) {
    TypeAsked(:final late) => late ? "Looking up what fits here" : null,
    TypeUnavailable(:final message) => message,
    TypeWaitsFor(:final location) => _chooseFirst(location),
  };

  String _chooseFirst(skir.ValueLocation location) {
    final field = switch (location.path.segments.lastOrNull) {
      skir.PathSegment_fieldWrapper(:final value) => value.name.titleCase(),
      _ => null,
    };
    final where = location.resource == resource
        ? ""
        : " in ${authored.nameOf(location.resource)}";
    if (field == null) return "Fill in what this follows from$where first.";
    final article = "aeiou".contains(field[0].toLowerCase()) ? "an" : "a";
    return "Choose $article $field$where first.";
  }

  /// Every resource shown here whose content decides a type.
  final _shown = <skir.ResourceId>{};

  void _show(skir.ResourceId resource, skir.AuthoringRecord record) {
    final hear = contentTypes?.onShown;
    if (hear == null || _shown.contains(resource)) return;
    if (!authored.catalog.namesContentTypes(record)) return;
    _shown.add(resource);
    hear(resource);
  }

  final RealmEditingBinding? edit;
  ResourceIssues? issues;

  /// The use whose values are shown for a book, by that book. Comes with
  /// [update].
  Map<skir.ResourceId, skir.ResourceId> viewedUses = const {};
  var _disposed = false;

  /// Updates view metadata without replacing an active operation's host.
  void update({
    required AuthoringDocument source,
    required PortablePresentationCapabilities capabilities,
    required bool available,
    required bool readOnly,
    ResourceIssues? issues,
    Map<skir.ResourceId, skir.ResourceId> viewedUses = const {},
    Future<skir.PreparedValue> Function(skir.ValuePreparationRequest)?
    prepareValue,
    Future<skir.ReadCollectionResponse> Function(skir.ReadCollectionRequest)?
    readCollection,
    AuthoredFormulas formulas = const AuthoredFormulas(),
    Future<skir.OfferTypesResponse> Function(skir.OfferTypesRequest)?
    offerTypes,
    AuthoredContentTypes? contentTypes,
  }) {
    this.contentTypes = contentTypes;
    _source = source;
    this.issues = issues;
    this.viewedUses = viewedUses;
    this.capabilities = capabilities;
    this.available = available;
    this.readOnly = readOnly;
    this.prepareValue = prepareValue;
    this.readCollection = readCollection;
    this.formulas = formulas;
    this.offerTypes = offerTypes;
  }

  @override
  EditControl? commitControl(
    skir.BindingRef reference, {
    required PortableInvocationContext context,
  }) {
    if (!enabled ||
        readOnly ||
        context.catalogGeneration != authored.generation ||
        edit == null ||
        location(reference, context: context) == null) {
      return null;
    }
    return edit!.control;
  }

  @override
  bool get enabled => !_disposed && available;

  @override
  PortablePresentationDocument get document {
    final observation = authored;
    final saved = observation.resource(resource);
    if (saved == null) {
      throw StateError("The authored resource is absent");
    }
    _show(resource, saved);
    final checked = observation.catalog;
    if (checked.snapshot.generation != observation.generation) {
      throw StateError("The authoring catalog is unavailable");
    }
    final record = saved.heldBy(resource, checked);
    final complete = checked.completeUse(record.configuration);
    final value = _recordValue(resource, saved);
    final schema = switch (complete) {
      final value? => CompletePortablePresentationBinding(
        skir.TypeUse.wrapNamed(value),
      ),
      null => PartialPortablePresentationBinding(record.configuration),
    };
    final observationIssues =
        issues ?? ResourceIssues.evaluate(document: observation);
    List<PortablePresentationDiagnostic> diagnosticsFor(skir.ResourceId id) =>
        observationIssues
            .currentFor(id)
            .map((issue) => issue.diagnostic)
            .toList();
    return PortablePresentationDocument(
      catalog: checked,
      queries: PortableExpressionQueries(
        catalog: checked,
        authored: observation,
      ),
      resourceDiagnostics: diagnosticsFor,
      root: material.layout,
      bindings: {
        presentationSubjectIdentifierBindingId: PortablePresentationBinding(
          schema: CompletePortablePresentationBinding(
            skir.TypeUse.wrapNamed(skir.resourceIdType),
          ),
          value: resource.toExpressionValue(),
        ),
        presentationSubjectAppearanceBindingId: PortablePresentationBinding(
          schema: CompletePortablePresentationBinding(
            skir.TypeUse.wrapNamed(canonicalReadModels.resourceAppearanceUse),
          ),
          value: checked.appearanceOf(record).toExpressionValue(),
        ),
        configuredValueBindingId: PortablePresentationBinding(
          schema: schema,
          value: value,
          editable: true,
          location: skir.ValueLocation(
            resource: resource,
            path: skir.ValuePath(segments: const []),
          ),
        ),
      },
      budget: budget,
      diagnosticFallback: PortableDiagnosticFallback.resource,
      diagnostics: diagnosticsFor(resource),
      role: role,
      material: material,
      activePresentations: {material.provider},
    );
  }

  @override
  skir.DataValue? read(
    skir.BindingRef reference, {
    required PortableInvocationContext context,
  }) {
    return context.read(reference, authored.generation);
  }

  @override
  skir.ValueLocation? location(
    skir.BindingRef reference, {
    required PortableInvocationContext context,
  }) {
    return context.location(reference, authored.generation);
  }

  @override
  skir.TypeUse? expectedType(
    skir.BindingRef reference, {
    required PortableInvocationContext context,
  }) {
    final target = location(reference, context: context);
    final observation = context.queries?.authored ?? authored;
    final checked = context.queries?.catalog ?? authored.catalog;
    final record = target == null
        ? null
        : observation
              .resource(target.resource)
              ?.heldBy(target.resource, checked);
    return record == null
        ? null
        : checked.valueTypeAt(
            record.configuration,
            target!.path,
            value: _recordValue(target.resource, record),
          );
  }

  /// What a presentation reads of [record], and what a write compares with to
  /// see whether that changed meanwhile.
  skir.DataValue _recordValue(
    skir.ResourceId resource,
    skir.AuthoringRecord record,
  ) {
    final catalog = authored.catalog;
    return catalog.valueInEffect(record.heldBy(resource, catalog));
  }

  @override
  Future<PortablePresentationWriteResult> write(
    skir.BindingRef reference,
    skir.DataValue value, {
    required PortableInvocationContext context,
  }) async {
    if (!enabled || readOnly) {
      return _reject("This presentation is read only");
    }
    final target = location(reference, context: context);
    if (target == null) {
      return _reject("The presentation binding is unavailable", target: target);
    }
    final binding = edit;
    if (binding == null) {
      return _reject("This presentation is read only", target: target);
    }
    final currentRecord = authored.resource(target.resource);
    if (!context.isCurrent(
      reference,
      authored.generation,
      currentRecord == null
          ? null
          : _recordValue(
              target.resource,
              currentRecord,
            ).editorValueAt(target.path),
    )) {
      return _reject(
        "The presentation value changed before this write",
        target: target,
      );
    }
    final result = await binding.prepare(
      label: "Edit value",
      from: _observation(context),
      apply: (operation) async {
        operation.observeExpressionReads(context.expressionReads);
        if (prepareValue case final prepare?) {
          await operation.setWithInitialization(target, value, prepare);
        } else {
          operation.set(target, value);
        }
        if (_disposed || !enabled || readOnly) {
          throw StateError("The presentation closed during preparation");
        }
      },
    );
    if (result case EditStageRejected(:final message)) {
      return _reject(message, target: target);
    }
    return const PortablePresentationWriteApplied();
  }

  @override
  Future<PortablePresentationWriteResult> execute(
    skir.EditorAction editorAction, {
    required PortableInvocationContext context,
  }) => _execute(editorAction, context: context);

  @override
  Future<PortablePresentationWriteResult> addCollectionItem(
    skir.BindingRef reference, {
    required PortableInvocationContext context,
  }) => _addCollectionItem(reference, context: context);

  @override
  PortableCollectionProjection projectCollection(
    String sourceId, {
    required skir.PresentationMaterial material,
    required PortableInvocationContext context,
    Set<skir.ResourceId>? among,
  }) => _projectCollection(
    sourceId,
    among: among,
    material: material,
    context: context,
  );

  @override
  PortableProjectedRows? openProjectedRows(
    String sourceId, {
    required skir.PresentationMaterial material,
    required skir.ExpressionNode? where,
  }) => _openProjectedRows(sourceId, material: material, where: where);

  @override
  PortableReportedRows? openReportedRows(skir.TypeDefinitionId type) =>
      switch ((edit, readCollection)) {
        (final binding?, final read?) => RealmReportedRows(
          editing: binding.workspace,
          read: read,
          type: type,
        ),
        _ => null,
      };

  @override
  PortableResourceProjection? projectResource(
    skir.ResourceId resource, {
    required PortableInvocationContext context,
  }) => _projectResource(resource, context: context);

  @override
  FormulaCompleter? formulaCompleter(skir.ValueLocation at) =>
      _formulaCompleter(at);

  @override
  FormulaExplainer? formulaExplainer(skir.ValueLocation at) =>
      _formulaExplainer(at);

  @override
  FormulaWatcher? formulaWatcher(skir.ValueLocation at) =>
      formulas.values?.call(at.resource);

  @override
  FormulaFixer? formulaFixer(skir.ValueLocation at) => _formulaFixer(at);

  @override
  CreatorTypes creatorTypes(skir.ValueLocation at) => _creatorTypes(at);

  @override
  SavedFormula? savedFormula(skir.ValueLocation at) => _savedFormula(at);

  @override
  List<String> placeOf(skir.ResourceId resource) => authored.placeOf(resource);

  @override
  Set<skir.ResourceId> whatLinksTo(
    skir.ResourceId target, {
    required Iterable<skir.EndpointId> ends,
    required Iterable<skir.EndpointId> through,
  }) => {
    ...authored.resourcesMatching(
      skir.ResourceFilter.createLinks(
        ends: ends,
        target: target,
        through: through,
      ),
    ),
  };

  @override
  PortableLinkTargets? openLinkTargets(
    skir.ValueLocation source, {
    required skir.PublishedCollection? collection,
  }) => _openLinkTargets(source, collection);

  @override
  PortableLinkPlanResult planLink(
    skir.ValueLocation source, {
    required Iterable<skir.ResourceId> targets,
    required PortableInvocationContext context,
  }) => _planLink(source, targets: targets, context: context);

  @override
  bool get canPrepareCounterpart => prepareValue != null;

  @override
  Future<void> Function()? creationInto(skir.ValueLocation collection) =>
      capabilities.creationInto?.call(collection);

  @override
  Future<PortablePresentationWriteResult> connectLink({
    required PortableLinkPlan plan,
    required PortableLinkTargetChoice target,
    required PortableLinkCounterpartRequest counterpart,
    required PortableInvocationContext context,
  }) => _connectLink(
    plan: plan,
    target: target,
    counterpart: counterpart,
    context: context,
  );

  @override
  PortablePresentationWriteResult disconnectLink(
    skir.LinkOccurrence occurrence, {
    required PortableInvocationContext context,
  }) => _disconnectLink(occurrence, context: context);

  /// Members of a resources binding: the link targets of the bound field, in
  /// link order. Links come from the document's link projections at or below
  /// the bound location, ordered by their item in the field's value.
  @override
  PortableResourcesProjection projectResources(
    skir.BindingRef source, {
    required PortableInvocationContext context,
    List<skir.ResourceId> arrivals = const [],
  }) => _projectResources(source, context: context, arrivals: arrivals);

  @override
  PortableGraphPlacement? graphPlacementOf(skir.ResourceId resource) =>
      switch (authored.resource(resource)) {
        final record? => _graphPlacement(record),
        null => null,
      };

  @override
  PortablePresentationWriteResult moveGraphNodes(
    List<PortableGraphPositionChange> changes, {
    required PortableInvocationContext context,
  }) => _moveGraphNodes(changes, context: context);

  @override
  PortablePresentationWriteResult resizeGraphNodes(
    List<PortableGraphSizeChange> changes, {
    required PortableInvocationContext context,
  }) => _resizeGraphNodes(changes, context: context);

  @override
  PortablePresentationWriteResult moveTimelineElements(
    List<PortableTimelineChange> changes, {
    required PortableInvocationContext context,
  }) => _moveTimelineElements(changes, context: context);

  @override
  bool canOwn(skir.ResourceId owner, skir.ResourceId resource) =>
      authored.owningField(owner, resource) != null;

  @override
  Future<PortablePresentationWriteResult> addMapRow(
    skir.BindingRef reference, {
    required PortableInvocationContext context,
  }) => _addMapRow(reference, context: context);

  PortablePresentationWriteResult _stage(
    String label,
    void Function(AuthoringEdit operation) apply, {
    bool independent = false,
    skir.ValueLocation? target,
    AuthoringDocument? from,
  }) {
    final binding = edit;
    if (!enabled || readOnly || binding == null) {
      return _reject("This presentation is read only", target: target);
    }
    final result = independent
        ? binding.workspace.edit(
            label: label,
            apply: apply,
            from: from ?? authored,
          )
        : binding.edit(label: label, apply: apply, from: from ?? authored);
    return switch (result) {
      EditStageRejected(:final message) => _reject(message, target: target),
      _ => const PortablePresentationWriteApplied(),
    };
  }

  PortablePresentationWriteResult _reject(
    String message, {
    skir.ValueLocation? target,
  }) => PortablePresentationWriteResult.rejected([
    PortablePresentationDiagnostic(
      code: "edit_rejected",
      message: message,
      severity: skir.DiagnosticSeverity.error,
      targets: target == null
          ? const []
          : [PortableDiagnosticTarget.value(target)],
    ),
  ]);

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    super.dispose();
  }
}

final class _AuthoredActionValue {
  const _AuthoredActionValue(this.value, this.reads);

  final skir.DataValue value;
  final List<skir.ValueLocation> reads;
}

import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// Selects the catalog presentation for a resource and adapts it to panel
/// capabilities, diagnostics, location reveal and page gestures. Host lifetime
/// follows the resource, binding and selected material; ordinary document
/// updates refresh that host without creating a separate editing journal.
final class AuthoredResourceEditor extends HookConsumerWidget {
  const AuthoredResourceEditor({
    required this.resource,
    required this.document,
    required this.role,
    required this.budget,
    this.edit,
    this.openResource,
    this.routedResource,
    this.prepareValue,
    this.invokeCommand,
    this.watchSearch,
    this.reload,
    this.onStatus,
    this.enabled = true,
    this.readOnly = false,
    this.fillAvailableSpace = false,
    super.key,
  });

  final skir.ResourceId resource;
  final AuthoringDocument document;
  final RealmEditingBinding? edit;
  final skir.PresentationRole role;
  final skir.EvaluationBudget budget;
  final ValueChanged<skir.ResourceId>? openResource;

  /// The resource open in the workspace, marked as routed by resources
  /// layouts.
  final skir.ResourceId? routedResource;
  final Future<skir.PreparedValue> Function(
    skir.ValuePreparationRequest request,
  )?
  prepareValue;
  final Future<void> Function(
    skir.CapabilityId capabilityId,
    skir.DataValue payload,
  )?
  invokeCommand;
  final Stream<skir.RealmPresentationSearchUpdate> Function(
    skir.RealmPresentationSearchRequest request,
  )?
  watchSearch;
  final Future<void> Function()? reload;
  final ValueChanged<String>? onStatus;
  final bool enabled;
  final bool readOnly;
  final bool fillAvailableSpace;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    useListenable(edit);
    final observation = edit?.document ?? document;
    final scope = ref.watch(selectedAuthoringScopeProvider);
    final projected = scope == null
        ? null
        : ref.watch(resourceIssuesProvider(scope));
    final issues =
        projected?.value ?? ResourceIssues.evaluate(document: observation);
    final workScope = ref.watch(localWorkScopeProvider);
    final engines = scope == null
        ? null
        : EngineActions.watch(context, ref, scope);
    final record = observation.resource(resource);
    final catalog = observation.catalog;
    final selected = record == null
        ? null
        : catalog.selectPresentation(record.configuration, role);
    final capabilities = PortablePresentationCapabilities(
      invokeCommand: invokeCommand,
      compute: scope == null
          ? null
          : ({
              required capabilityId,
              required payload,
              required expectedResultType,
            }) => ref
                .read(authoredResourceCommandsProvider(scope))
                .compute(
                  capabilityId: capabilityId,
                  payload: payload,
                  expectedResultType: expectedResultType,
                ),
      watchSearch: watchSearch,
      reload: reload,
      openResource: openResource,
      prepareValue: prepareValue,
      live: scope == null ? null : EngineLiveViews(scope),
      emitEvent: engines?.emit,
      fillField: engines?.fill,
      watchEvent: useMemoized(() => engines?.availabilityOf, [
        engines?.events,
        engines?.destination,
      ]),
      resourceAction: scope == null
          ? null
          : (action, invocation) async {
              final selected = ref
                  .read(selectionProvider)
                  .whereType<AuthoringResourceIdentifier>()
                  .where((item) => item.scope == scope)
                  .map((item) => item.resourceId)
                  .toList();
              final targets = selected.contains(resource)
                  ? selected
                  : [resource];
              final runner = ResourceOperationRunner(
                ref: ref,
                context: context,
                scope: scope,
                workspace:
                    edit?.workspace ?? ref.read(realmEditingProvider(scope)),
                commands: ref.read(authoredResourceCommandsProvider(scope)),
                invocation: captureResourceOperationInvocation(
                  document: observation,
                  targets: targets,
                ),
                label: "Resource action",
                canMutate: () =>
                    context.mounted &&
                    enabled &&
                    !readOnly &&
                    edit != null &&
                    !edit!.blocked,
              );
              try {
                await ResourceActionDispatcher(
                  catalog: catalog,
                  context: invocation.withBindings(
                    resourceActionContext(observation, targets).bindings,
                  ),
                  isCurrent: () => runner.isCurrent,
                  navigate: runner.navigate,
                  create: (type, owner, supplied) => ref
                      .read(resourceCreationProvider(scope))
                      .createOwnedResource(
                        context: context,
                        type: type,
                        owner: owner,
                        supplied: supplied,
                      ),
                  invokeCommand: runner.invokeCommand,
                  reload: runner.reload,
                  prepare: runner.prepare,
                ).dispatch(action);
                return const PortablePresentationWriteApplied();
              } on Object catch (error) {
                return PortablePresentationWriteResult.rejected([
                  PortablePresentationDiagnostic(
                    code: "resource_action_failed",
                    message: error.toString(),
                    severity: skir.DiagnosticSeverity.error,
                  ),
                ]);
              } finally {
                runner.dispose();
              }
            },
    );
    Future<skir.ReadCollectionResponse> readCollection(
      skir.ReadCollectionRequest request,
    ) => ref
        .read(authoredResourceCommandsProvider(scope!))
        .readCollection(request);
    Future<skir.CompleteFormulaResponse> completeFormula(
      skir.CompleteFormulaRequest request,
    ) => ref
        .read(authoredResourceCommandsProvider(scope!))
        .completeFormula(request);
    Future<skir.DisplayFormulaResponse> displayFormula(
      skir.DisplayFormulaRequest request,
    ) => ref
        .read(authoredResourceCommandsProvider(scope!))
        .displayFormula(request);
    Future<skir.ExplainFormulaResponse> explainFormula(
      skir.ExplainFormulaRequest request,
    ) => ref
        .read(authoredResourceCommandsProvider(scope!))
        .explainFormula(request);
    final host = useMemoized(
      () => selected is SelectedEditorPresentation
          ? AuthoredPresentationHost(
              resource: resource,
              source: observation,
              edit: edit,
              material: selected.material,
              role: selected.resolvedRole,
              budget: budget,
              capabilities: capabilities,
              available: enabled,
              readOnly: readOnly || edit == null,
              prepareValue: prepareValue,
              readCollection: scope == null ? null : readCollection,
              completeFormula: scope == null ? null : completeFormula,
              displayFormula: scope == null ? null : displayFormula,
              explainFormula: scope == null ? null : explainFormula,
              issues: issues,
            )
          : null,
      [
        resource,
        edit,
        switch (selected) {
          SelectedEditorPresentation(:final material) => material,
          _ => null,
        },
        if (selected is SelectedEditorPresentation)
          selected.resolvedRole
        else
          null,
        budget,
      ],
    );
    useEffect(() => host?.dispose, [host]);
    host?.update(
      source: observation,
      issues: issues,
      capabilities: capabilities,
      available: enabled,
      readOnly: readOnly || edit == null,
      prepareValue: prepareValue,
      readCollection: scope == null ? null : readCollection,
      completeFormula: scope == null ? null : completeFormula,
      displayFormula: scope == null ? null : displayFormula,
      explainFormula: scope == null ? null : explainFormula,
    );
    if (record == null) {
      return _diagnostic(context, "This was deleted");
    }
    final presentation = switch (selected) {
      SelectedEditorPresentation() => _renderSelected(
        host!,
        capabilities,
        authoringScope: scope,
        hostContext:
            engines?.hostContext(activeResource: routedResource) ??
            HostContext(activeResource: routedResource),
        searchHistoryNamespace: workScope.searchHistoryNamespace,
      ),
      // The library, for one, holds things and has nothing of its own.
      MissingEditorPresentation()
          when role == skir.PresentationRole.inspector =>
        Text(
          "Nothing to fill in here. What it holds is on its own page.",
          style: context.theme.textTheme.bodyMedium?.copyWith(
            color: Surface.secondaryForegroundOf(context),
          ),
        ),
      MissingEditorPresentation() => _diagnostic(
        context,
        "The panel does not know how to show this. Your work is safe. Update "
        "the extension it comes from and open it again.",
      ),
      ConflictingEditorPresentation(:final candidates) => _diagnostic(
        context,
        "${candidates.length} extensions each want to show this in their own "
        "way, so it is not shown. Turn one of them off.",
      ),
      null => _diagnostic(context, "This was deleted"),
      UnavailableEditorPresentation(:final presentation) => _diagnostic(
        context,
        "This cannot be shown because ${presentation.name} of "
        "${presentation.namespace} does not work. Update that extension.",
      ),
    };
    if (scope == null) return presentation;
    return PortableLocationRevealScope(
      presentation: role,
      controller: ref.watch(realmLocationRevealProvider(scope)),
      child: PortableLocationTarget(
        focusWhenEmpty: role == skir.PresentationRole.inspector,
        location: skir.ValueLocation(
          resource: resource,
          path: skir.ValuePath(segments: const []),
        ),
        child: presentation,
      ),
    );
  }

  Widget _renderSelected(
    AuthoredPresentationHost host,
    PortablePresentationCapabilities capabilities, {
    required AuthoringScope? authoringScope,
    required HostContext hostContext,
    required String? searchHistoryNamespace,
  }) {
    final renderer = PortablePresentationRenderer(
      key: ValueKey(resource),
      host: host,
      hostContext: hostContext,
      fillAvailableSpace: fillAvailableSpace,
      onStatus: onStatus,
      scopeBuilder:
          ({
            required host,
            required document,
            required bindings,
            required reportStatus,
            required operations,
          }) => PortablePresentationScope(
            bindings: bindings,
            budget: document.budget,
            queries: document.queries,
            resourceDiagnostics: document.resourceDiagnostics,
            enabled: host.enabled,
            readOnly: host.readOnly,
            watchSearch: capabilities.watchSearch,
            openResource: capabilities.openResource,
            routedResource: routedResource,
            reportStatus: reportStatus,
            operations: operations,
            catalog: document.catalog,
            resource: resource,
            searchHistoryNamespace: searchHistoryNamespace,
            role: document.role,
            material: document.material,
            initialPresentationIds: document.activePresentations,
            slots: document.slots,
            host: host,
          ),
    );
    if (authoringScope == null) return renderer;
    return AuthoredResourcesInteractions(
      authoringScope: authoringScope,
      binding: edit,
      prepareValue: prepareValue,
      child: renderer,
    );
  }
}

extension on LocalWorkScope {
  String? get searchHistoryNamespace => when((user, organization) {
    if (user == null || organization == null) return null;
    return "user:$user:organization:${organization.id}";
  });
}

Widget _diagnostic(BuildContext context, String message) => Text(
  message,
  style: context.theme.textTheme.bodyMedium?.copyWith(
    color: context.colors.contentDanger,
  ),
);

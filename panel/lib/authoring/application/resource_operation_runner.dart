import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// Owns one captured invocation through input, consent and local admission.
/// Target identity is independent of subsequent changes to global selection.
/// Realm previews are proposals over a captured saved observation and local
/// overlay. Consent precedes local staging; selection and route recovery
/// run only after staging succeeds. Navigation, catalog and access changes
/// expire prompts, while invocation and input revisions reject unrelated replies.
final class ResourceOperationRunner {
  ResourceOperationRunner({
    required this.ref,
    required this.context,
    required this.scope,
    required this.workspace,
    required this.commands,
    required this.invocation,
    required this.label,
    this.tone,
    this.canMutate,
  }) : _router = ref.read(navigationRouterProvider),
       _navigation = ref.read(navigationRouterProvider).navigationRevision {
    _router.addListener(_cancelExpiredDialog);
    workspace.addListener(_cancelExpiredDialog);
    _commandsLease = ref.listenManual(
      authoredResourceCommandsProvider(scope),
      (_, _) {},
    );
  }

  final WidgetRef ref;
  final BuildContext context;
  final AuthoringScope scope;
  final RealmEditing workspace;
  final AuthoredResourceCommands commands;
  final skir.OperationInvocation invocation;
  final String label;
  final skir.HeaderActionTone? tone;
  final bool Function()? canMutate;
  late final ProviderSubscription<AuthoredResourceCommands> _commandsLease;
  final NavigationRouter _router;
  final int _navigation;
  bool _closed = false;
  bool _navigating = false;
  bool _mutating = false;
  ModalRoute<dynamic>? _ownedDialog;

  void _cancelExpiredDialog() {
    if (isCurrent && (!_mutating || mutationAllowed)) return;
    final route = _ownedDialog;
    _ownedDialog = null;
    if (route != null && route.isActive) route.navigator?.removeRoute(route);
  }

  Future<T?> _showOwnedDialog<T>({
    required BuildContext context,
    required WidgetBuilder builder,
  }) async {
    try {
      return await showAdvancedDialog<T>(
        context: context,
        builder: (dialogContext) {
          _ownedDialog = ModalRoute.of(dialogContext);
          return builder(dialogContext);
        },
      );
    } finally {
      _ownedDialog = null;
    }
  }

  bool get isCurrent => !_closed && _locationIsCurrent;

  bool get _locationIsCurrent =>
      ref.context.mounted &&
      context.mounted &&
      !workspace.workspace.closed &&
      workspace.document.generation == invocation.catalog &&
      ref.read(selectedAuthoringScopeProvider) == scope &&
      (_router.navigationRevision == _navigation ||
          _navigating && _router.navigationRevision == _navigation + 1);

  bool get mutationAllowed => isCurrent && (canMutate?.call() ?? true);

  Future<void> navigate(
    skir.ResourceId resource,
    skir.ResourceNavigationMode mode,
  ) async {
    if (!isCurrent) return;
    _navigating = true;
    await ref
        .read(realmSurfaceNavigationProvider)
        .navigate(scope, resource, mode, isCurrent: () => _locationIsCurrent);
  }

  Future<void> invokeCommand(
    skir.CapabilityId capability,
    skir.DataValue payload,
  ) async {
    if (!mutationAllowed) return;
    _mutating = true;
    final result = await commands.invokeCommand(
      capabilityId: capability,
      payload: payload,
    );
    await handleRealmCommandResult(
      result,
      isCurrent: () => isCurrent,
      reload: commands.reload,
      openResource: (resource) =>
          navigate(resource, skir.ResourceNavigationMode.open),
      reportStatus: _showFailure,
    );
  }

  Future<void> reload() async {
    if (!mutationAllowed) return;
    _mutating = true;
    await commands.reload();
  }

  /// The input with a place on the page that [targets] go to, when nobody showed
  /// one.
  ({skir.DataValue input, skir.ResourceId page})? _settle(
    skir.CapabilityId capability,
    List<skir.ResourceId> targets,
    skir.DataValue? input,
  ) {
    final document = workspace.document;
    final operation = document.catalog.snapshot.resourceOperations
        .firstWhereOrNull((it) => it.capability == capability);
    return operation == null || input == null
        ? null
        : document.withSettling(
            operation,
            input,
            targets,
            near: ref.read(canvasCentersProvider).lastOn,
          );
  }

  /// Runs [capability] on [targets]. The person already [accepted] what they
  /// read while they held, or null when nothing asked them yet.
  Future<void> prepare(
    skir.CapabilityId capability,
    List<skir.ResourceId> targets,
    skir.DataValue? initialInput, {
    ActionConsequence? accepted,
  }) async {
    if (!mutationAllowed) return;
    _mutating = true;
    var ahead = initialInput == null
        ? ref
              .read(preparedAheadProvider(scope))
              .take(workspace, capability, targets)
        : null;
    final call = skir.OperationInvocation(
      invocationId: ahead?.invocation.invocationId ?? invocation.invocationId,
      catalog: invocation.catalog,
      targets: targets,
      origin: skir.OperationOrigin(
        container: invocation.origin.container,
        occurrences: invocation.origin.occurrences.where(
          (occurrence) =>
              targets.contains(occurrence.target.resource) ||
              targets.contains(occurrence.source),
        ),
      ),
    );
    OperationInputDraft? input;
    final answers = <skir.PreparationChoiceId, skir.PreparationChoiceAnswer>{};
    var choices = <skir.PreparationChoice>[];
    var problems = <skir.OperationInputProblem>[];
    String? retryMessage;
    var revision = 0;
    try {
      final definition = workspace.document.catalog.snapshot.capabilities
          .whereType<skir.CapabilityDefinition_authoringWrapper>()
          .map((item) => item.value)
          .where((item) => item.capabilityId == capability)
          .firstOrNull;
      if (definition == null) {
        throw StateError("The authoring capability is unavailable");
      }
      if (definition.input case final inputDefinition?) {
        final prepared = await commands.prepareValue(
          skir.ValuePreparationRequest(
            catalog: invocation.catalog,
            target: skir.PreparationTarget.wrapValue(inputDefinition.type),
            suppliedValue: initialInput,
          ),
        );
        if (!mutationAllowed) return;
        final value = switch (prepared.content) {
          skir.PreparedContent_valueWrapper(:final value) => value,
          _ => throw StateError(
            "Operation input preparation returned a record",
          ),
        };
        input = OperationInputDraft(
          catalog: workspace.document.catalog,
          type: inputDefinition.type,
          value: value,
        );
      } else if (initialInput != null) {
        throw StateError("This authoring action does not accept input");
      }

      var submit = true;
      while (mutationAllowed) {
        if (!submit) {
          final accepted = await _showInput(
            invocation: call,
            input: input,
            presentation: definition.input?.presentation,
            candidateSearches: _candidateSearches(capability),
            problems: problems,
            choices: choices,
            answers: answers,
            retryMessage: retryMessage,
          );
          if (!accepted || !mutationAllowed) return;
          revision++;
        }
        submit = false;
        final submittedInput = input?.revision;
        final settling = _settle(capability, targets, input?.value);
        final early = ahead;
        ahead = null;
        final result =
            await (early?.answer ??
                commands.prepareAuthoringAction(
                  skir.PrepareAuthoringActionRequest(
                    invocation: call,
                    action: skir.AuthoringAction.createOperation(
                      capability: capability,
                      input: settling?.input ?? input?.value,
                      choices: answers.values,
                    ),
                    context: workspace.captureOperationContext().context,
                    inputRevision: revision,
                  ),
                ));
        if (!mutationAllowed) return;
        if (input?.revision != submittedInput) continue;
        switch (result) {
          case skir.AuthoringActionResult_needsInputWrapper(:final value):
            _requireResponse(
              call,
              value.invocationId,
              value.inputRevision,
              revision,
            );
            if (value.normalizedInput case final normalized?) {
              input?.normalize(normalized, submittedRevision: submittedInput!);
            }
            choices = value.choices.toList();
            problems = value.problems.toList();
            retryMessage = null;
          case skir.AuthoringActionResult_previewWrapper(:final value):
            _requireResponse(
              call,
              value.invocationId,
              value.inputRevision,
              revision,
            );
            final askedRevision = input?.revision;
            final consequence = switch (value.consequence) {
              final told? => ActionConsequence.resolved(told),
              null => null,
            };
            final losses = _lossesIn(value.edit);
            if (!await _agreed(consequence, accepted, losses)) return;
            if (!mutationAllowed || input?.revision != askedRevision) {
              continue;
            }
            final before = workspace.document;
            final group = workspace.workspace.createGroup(
              label: label,
              lifetime: EditGroupLifetime.operation,
              commits: EditCommitAdmission.requiredDependencies,
            );
            final staged = workspace.stagePrepared(
              group: group,
              label: label,
              edit: value.edit,
            );
            if (staged is EditStaged) {
              _applySelection(value.selection);
              if (settling != null && context.mounted) {
                ref
                    .read(leftPagesProvider(scope))
                    .bring(settling.page, targets, context: context);
              }
              _navigating = true;
              await ref
                  .read(realmSurfaceNavigationProvider)
                  .recoverRemovedRoute(
                    scope,
                    before,
                    workspace.document,
                    isCurrent: () => isCurrent,
                  );
              return;
            }
            workspace.disposeEmptyGroup(group);
            retryMessage = staged is EditStageRejected
                ? staged.message
                : "The operation made no changes";
          case skir.AuthoringActionResult_staleObservationErrorWrapper():
            await workspace.refreshConfirmed();
            answers.clear();
            choices = [];
            retryMessage =
                "Saved resources changed. Review the input and retry";
          default:
            await _showFailure(_failure(result));
            return;
        }
      }
    } on Object catch (error) {
      if (isCurrent) await _showFailure(error.toString());
    } finally {
      input?.dispose();
    }
  }

  /// The candidate searches the catalog publishes for top level input fields
  /// of [capability], keyed by field name. Each is the operation capability,
  /// then `/candidates/`, then the field name.
  Map<String, skir.CapabilityId> _candidateSearches(
    skir.CapabilityId capability,
  ) {
    final prefix = "${capability.value}/candidates/";
    return {
      for (final search
          in workspace.document.catalog.snapshot.capabilities
              .whereType<skir.CapabilityDefinition_searchWrapper>())
        if (search.value.capabilityId.value.startsWith(prefix) &&
            !search.value.capabilityId.value
                .substring(prefix.length)
                .contains("."))
          search.value.capabilityId.value.substring(prefix.length):
              search.value.capabilityId,
    };
  }

  skir.SearchCapabilityDefinition? _searchOf(skir.CapabilityId capability) =>
      workspace.document.catalog.snapshot.capabilities
          .whereType<skir.CapabilityDefinition_searchWrapper>()
          .map((search) => search.value)
          .where((search) => search.capabilityId == capability)
          .firstOrNull;

  void _requireResponse(
    skir.OperationInvocation call,
    skir.InvocationId id,
    int received,
    int submitted,
  ) {
    if (id != call.invocationId || received != submitted) {
      throw StateError("The operation response belongs to another invocation");
    }
  }

  void _applySelection(skir.OperationSelectionEffect effect) {
    if (!isCurrent) return;
    switch (effect) {
      case skir.OperationSelectionEffect_replaceWrapper(:final value):
        if (value.any((id) => workspace.document.entry(id) == null)) {
          throw StateError(
            "The result selection references an absent resource",
          );
        }
        ref.read(selectionProvider.notifier).selectAll([
          for (final resource in value)
            AuthoringResourceIdentifier.inScope(scope, resource),
        ]);
      case skir.OperationSelectionEffect.unchanged:
        break;
      default:
        throw StateError("The selection effect is unavailable");
    }
  }

  /// The names of the resources it runs on, as many as a person reads.
  List<String> _subjects({int most = 5}) {
    final document = workspace.document;
    final names = [
      for (final target in invocation.targets)
        if (document.resource(target) case final record?)
          document.catalog.appearanceOf(record).name,
    ];
    // One line more would only say that there is one more.
    return names.length <= most + 1
        ? names
        : [...names.take(most), "and ${names.length - most} more"];
  }

  /// Whether the person says yes to [consequence], which can weigh more now than
  /// what they [accepted] while they held.
  ///
  /// What undo brings back needs no question when nothing asked for a hold, such
  /// as a drop: the undo is the way back. A formula that stops working somewhere
  /// else is always told, since nobody sees that happen.
  Future<bool> _agreed(
    ActionConsequence? consequence,
    ActionConsequence? accepted,
    DeletionLosses losses,
  ) async {
    if (consequence == null) return mutationAllowed;
    final heldEnough =
        accepted != null && accepted.weight.index >= consequence.weight.index;
    if (consequence.readFirst == null &&
        losses.formulas.isEmpty &&
        (consequence.isUndoable || heldEnough)) {
      return mutationAllowed;
    }
    return await _showOwnedDialog<bool>(
          context: context,
          builder: (context) => ConsequenceDialog(
            label: label,
            consequence: consequence,
            about: _subjects(),
            details: losses.isEmpty ? null : DeletionLossesList(losses: losses),
            destructive: tone == skir.HeaderActionTone.destructive,
          ),
        ) ??
        false;
  }

  /// What [edit] deletes takes along. An edit that no longer applies tells
  /// nothing here, because staging it says why.
  DeletionLosses _lossesIn(skir.PreparedEdit edit) {
    final before = workspace.document;
    final branch = AuthoringEdit.fromDocument(before);
    try {
      branch.applyPrepared(edit);
    } on Object {
      return const DeletionLosses(links: [], formulas: []);
    }
    return before.lossesIn(branch.toDocument());
  }

  Future<bool> _showInput({
    required skir.OperationInvocation invocation,
    required OperationInputDraft? input,
    required skir.PresentationId? presentation,
    required Map<String, skir.CapabilityId> candidateSearches,
    required List<skir.OperationInputProblem> problems,
    required List<skir.PreparationChoice> choices,
    required Map<skir.PreparationChoiceId, skir.PreparationChoiceAnswer>
    answers,
    required String? retryMessage,
  }) async {
    // Choices answered against older saved resources no longer hold.
    Future<skir.ReadCollectionResponse> readCandidates(
      skir.ReadCollectionRequest request,
    ) async {
      if (!mutationAllowed) throw StateError("The operation has ended");
      final response = await commands.readCollection(request);
      if (response
          case skir.ReadCollectionResponse_staleObservationErrorWrapper() ||
              skir.ReadCollectionResponse_catalogChangedErrorWrapper()) {
        answers.clear();
      }
      return response;
    }

    final host = input?.createHost(
      presentation: presentation,
      candidateSearches: candidateSearches,
      candidates: (capability) => switch (_searchOf(capability)) {
        final search? when candidateSearches.containsValue(capability) =>
          RealmOperationCandidates(
            editing: workspace,
            read: readCandidates,
            definition: search,
            invocation: invocation,
          ),
        _ => null,
      },
      reported: (type) => RealmReportedRows(
        editing: workspace,
        read: readCandidates,
        type: type,
      ),
      capabilities: PortablePresentationCapabilities(
        watchSearch: (request) async* {
          final revision = input.revision;
          for (var retry = 0; retry < 2 && mutationAllowed; retry++) {
            final scoped =
                (request.toMutable()
                      ..operationContext = skir.OperationSearchContext(
                        invocation: invocation,
                        context: workspace.captureOperationContext().context,
                        inputRevision: revision,
                      ))
                    .toFrozen();
            var stale = false;
            // Delegate cancellation even while the realm has no update to send.
            yield* commands.watchSearch(scoped).takeWhile((update) {
              if (!mutationAllowed || input.revision != revision) return false;
              if (update
                  case skir.RealmPresentationSearchUpdate_staleObservationErrorWrapper(
                    :final value,
                  )) {
                stale = value.subscriptionId == scoped.subscriptionId;
              }
              return !stale;
            });
            if (!stale) return;
            await workspace.refreshConfirmed();
            answers.clear();
          }
          throw StateError(
            "Saved resources changed. Submit to review the operation",
          );
        },
      ),
    );
    try {
      return await _showOwnedDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
              title: Text(label),
              content: Surface(
                color: context.colors.surfaceRaised,
                child: SizedBox(
                  width: 480,
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 12,
                      children: [
                        if (retryMessage != null) Text(retryMessage),
                        if (host != null)
                          PortablePresentationRenderer(host: host),
                        for (final problem in problems) Text(problem.message),
                        for (final choice in choices)
                          _choiceControl(choice, answers),
                      ],
                    ),
                  ),
                ),
              ),
              actions: [
                Button(
                  label: "Cancel",
                  strength: ButtonStrength.plain,
                  onPressed: () => Navigator.of(context).pop(false),
                ),
                Button(
                  label: retryMessage == null ? "Submit" : "Retry",
                  strength: ButtonStrength.solid,
                  onPressed: () => Navigator.of(context).pop(true),
                ),
              ],
            ),
          ) ??
          false;
    } finally {
      host?.dispose();
    }
  }

  Widget _choiceControl(
    skir.PreparationChoice choice,
    Map<skir.PreparationChoiceId, skir.PreparationChoiceAnswer> answers,
  ) {
    final id = switch (choice) {
      skir.PreparationChoice_sourceWrapper(:final value) => value.choiceId,
      skir.PreparationChoice_counterpartWrapper(:final value) => value.choiceId,
      _ => throw StateError("The operation choice is unavailable"),
    };
    final title = switch (choice) {
      skir.PreparationChoice_sourceWrapper(:final value) => value.label,
      skir.PreparationChoice_counterpartWrapper(:final value) => value.label,
      _ => "Choice",
    };
    final options = switch (choice) {
      skir.PreparationChoice_sourceWrapper(:final value) => {
        for (final candidate in value.candidates)
          skir.PreparationChoiceAnswer.createSource(
            choiceId: id,
            occurrence: candidate.occurrence,
          ): candidate.label,
      },
      skir.PreparationChoice_counterpartWrapper(:final value) => {
        for (final candidate in value.candidates)
          skir.PreparationChoiceAnswer.createCounterpart(
            choiceId: id,
            counterpart: candidate.counterpart,
          ): candidate.label,
      },
      _ => <skir.PreparationChoiceAnswer, String>{},
    };
    if (!options.containsKey(answers[id])) answers.remove(id);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        ExcludeSemantics(child: SectionTitle(title: title, maxLines: null)),
        StatefulBuilder(
          builder: (context, setState) =>
              Dropdown<skir.PreparationChoiceAnswer>(
                semanticLabel: title,
                selected: answers[id],
                initialization: SelectionInitializationPolicy.explicit,
                choices: [
                  for (final MapEntry(key: answer, value: label)
                      in options.entries)
                    Choice(value: answer, label: label),
                ],
                onSelected: (answer) => setState(() => answers[id] = answer),
              ),
        ),
      ],
    );
  }

  String _failure(skir.AuthoringActionResult result) {
    final diagnostics = switch (result) {
      skir.AuthoringActionResult_invalidErrorWrapper(:final value) =>
        value.diagnostics,
      skir.AuthoringActionResult_unavailableErrorWrapper(:final value) =>
        value.diagnostics,
      skir.AuthoringActionResult_permissionDeniedErrorWrapper(:final value) =>
        value.diagnostics,
      skir.AuthoringActionResult_failedErrorWrapper(:final value) =>
        value.diagnostics,
      _ => null,
    };
    return diagnostics == null || diagnostics.isEmpty
        ? "The operation is unavailable. Refresh the Realm and try again"
        : diagnostics.map((item) => item.message).join("\n");
  }

  Future<void> _showFailure(String message) => _showOwnedDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(label),
      content: Text(message),
      actions: [
        Button(
          label: "Close",
          strength: ButtonStrength.plain,
          autofocus: true,
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    ),
  );

  void dispose() {
    _closed = true;
    _cancelExpiredDialog();
    _commandsLease.close();
    _router.removeListener(_cancelExpiredDialog);
    workspace.removeListener(_cancelExpiredDialog);
  }
}

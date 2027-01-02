import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "inspector_sections.dart";
part "new_configuration.dart";

/// Where the layout of a resource leaves room for the links that lead to it. The
/// Realm names it, since only the panel knows them while a creator edits.
const incomingSlot = "resource.incoming";

/// Where the layout of a resource leaves room for what the realm shares with
/// it, which are not fields of its own.
const configurationSlot = "resource.configuration";

/// Owns a view binding into retained Realm work, plus its review and apply
/// controls. Rebinding or disposal detaches the view without discarding edits.
/// Type argument changes require existing related work to be resolved first,
/// then use Realm preview and preparation before staging through this binding.
final class AuthoredResourceInspection extends StatefulWidget {
  const AuthoredResourceInspection({
    required this.resource,
    required this.workspace,
    required this.commands,
    this.role = skir.PresentationRole.inspector,
    this.commitPolicy = EditorCommitPolicy.autosaveChanges,
    this.openResource,
    this.routedResource,
    this.part,
    this.conflictShownElsewhere = false,
    super.key,
  });

  final skir.ResourceId resource;
  final RealmEditing workspace;
  final AuthoredResourceCommands commands;
  final skir.PresentationRole role;
  final EditorCommitPolicy commitPolicy;
  final ValueChanged<skir.ResourceId>? openResource;

  /// The resource open in the workspace, marked as routed by resources
  /// layouts.
  final skir.ResourceId? routedResource;

  /// The value inside the resource that is inspected instead of all of it.
  final ResourcePart? part;

  /// Whether the page beside this already asks which values stay, so it is not
  /// asked twice.
  final bool conflictShownElsewhere;

  @override
  State<AuthoredResourceInspection> createState() =>
      _AuthoredResourceInspectionState();
}

final class _AuthoredResourceInspectionState
    extends State<AuthoredResourceInspection> {
  late RealmEditingBinding _binding;

  /// The book whose uses can need a look because of what is edited here.
  skir.ResourceId? _used;

  @override
  void initState() {
    super.initState();
    _attach();
  }

  /// A change to a book with uses waits until its author has seen which of them
  /// need a look.
  void _attach() {
    _used = widget.workspace.document.usedBookShapedBy(widget.resource);
    _binding = widget.workspace.attach(
      widget.resource,
      policy: _used == null
          ? widget.commitPolicy
          : EditorCommitPolicy.applyResource,
    )..addListener(_updated);
  }

  void _updated() {
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(covariant AuthoredResourceInspection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.workspace != oldWidget.workspace ||
        widget.resource != oldWidget.resource ||
        widget.commitPolicy != oldWidget.commitPolicy) {
      _binding
        ..removeListener(_updated)
        ..detach();
      _attach();
    }
  }

  @override
  void dispose() {
    _binding
      ..removeListener(_updated)
      ..detach();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final relatedWork = widget.workspace.hasWorkFor(widget.resource);
    final configuration = _binding.document
        .resource(widget.resource)
        ?.configuration;
    final needsReview = _binding.phase?.needsReview ?? false;
    final inspectsAll =
        widget.role == skir.PresentationRole.inspector && widget.part == null;
    final editor = _editor(
      widget.role,
      surroundings: {
        if (inspectsAll)
          incomingSlot: StepColumn(
            gap: context.spacing.space3,
            children: [
              IncomingLinksTable(
                binding: _binding,
                commands: widget.commands,
                openResource: widget.openResource,
              ),
              UsesTable(
                binding: _binding,
                commands: widget.commands,
                openResource: widget.openResource,
              ),
            ],
          ),
        if (inspectsAll && configuration != null)
          configurationSlot: _InspectorSections(
            key: ObjectKey(_binding),
            binding: _binding,
            commands: widget.commands,
            openResource: widget.openResource,
          ),
      },
      enabled: _binding.document.entry(widget.resource) != null,
      readOnly: !_binding.control.canEdit,
    );

    final workspace = widget.role == skir.PresentationRole.workspace;
    // The workspace takes the page to its edge, and what comes above or below
    // it brings its own room.
    Widget beside(Widget child) => RoomAround(
      room: EdgeInsets.symmetric(
        horizontal: PageRoom.of(context).left,
        vertical: context.spacing.space2,
      ),
      child: child,
    );
    final above = [
      if (needsReview && !widget.conflictShownElsewhere)
        AuthoringConflictNotice(
          workspace: widget.workspace,
          group: _binding.editingGroup,
          onDiscard: _binding.control.state.canDiscard
              ? _binding.control.discard
              : null,
        ),
      if (configuration != null && widget.part == null)
        AuthoredTypeArgumentEditor(
          selection: configuration,
          catalog: _binding.document.catalog,
          creatorTypes: CreatorTypes(
            nameOf: _binding.document.nameOf,
            offered: () => offeredRealmTypes(
              editing: widget.workspace,
              offer: widget.commands.types.offer,
              at: skir.ValueLocation(
                resource: widget.resource,
                path: editorRootPath,
              ),
            ),
          ),
          preview: (requested) => widget.commands.previewTypeArguments(
            resource: widget.resource,
            requested: requested,
          ),
          commit: (preview) async {
            final prepared = await widget.commands.prepareTypeArguments(
              preview,
            );
            return switch (prepared) {
              skir.PrepareTypeArgumentChangeResponse_preparedWrapper(
                :final value,
              ) =>
                _binding.stagePrepared(
                  label: "Change type arguments",
                  edit: value.edit,
                ),
              skir.PrepareTypeArgumentChangeResponse_needsInputWrapper() =>
                const EditStageResult.rejected(
                  "The type change needs more input",
                  null,
                ),
              skir.PrepareTypeArgumentChangeResponse_rejectedErrorWrapper() =>
                const EditStageResult.rejected(
                  "The Realm rejected the type change",
                  null,
                ),
              _ => const EditStageResult.rejected(
                "The type change result is unavailable",
                null,
              ),
            };
          },
          enabled: !relatedWork && !_binding.saving,
          disabledMessage: relatedWork
              ? "Save or discard local edits before changing type arguments"
              : null,
          onStatus: (message) {
            _binding.reportStatus(message);
          },
        ),
      // A section lists its members here, so creating one belongs here too.
      if (workspace &&
          configuration != null &&
          _binding.document.catalog.isRealmSection(configuration))
        _InspectorSections(
          key: ObjectKey(_binding),
          binding: _binding,
          commands: widget.commands,
          openResource: widget.openResource,
          creationOnly: true,
        ),
      if (workspace)
        ViewAsChoice(document: _binding.document, page: widget.resource),
    ];
    final below = [
      if (_used case final used?)
        UsesToLookAt(
          before: widget.workspace.workspace.confirmed,
          after: _binding.document,
          book: used,
        ),
      if (_binding.status case final message?) Text(message),
      if (!needsReview) ApplyControls(control: _binding.control),
      for (final group in _binding.relatedGroups.where(
        (group) => group.showControls,
      ))
        EditingGroupPanel(
          workspace: widget.workspace.workspace,
          id: group.id,
          review: () =>
              RealmEditingReview(workspace: widget.workspace, id: group.id),
        ),
    ];
    if (!workspace) {
      return StepColumn(
        gap: context.spacing.space2,
        children: [...above, editor, ...below],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ...above.map(beside),
        Expanded(child: editor),
        ...below.map(beside),
      ],
    );
  }

  AuthoredResourceEditor _editor(
    skir.PresentationRole role, {
    required bool enabled,
    required bool readOnly,
    Map<String, Widget> surroundings = const {},
  }) => AuthoredResourceEditor(
    key: ValueKey(role),
    resource: widget.resource,
    part: widget.part,
    document: _binding.document,
    edit: _binding,
    role: role,
    budget: skir.EvaluationBudget(maxSteps: 10000, maxCollectionItems: 10000),
    invokeCommand: _invokeCommand,
    onStatus: (message) {
      _binding.reportStatus(message);
    },
    openResource: widget.openResource,
    routedResource: widget.routedResource,
    commands: widget.commands,
    enabled: enabled,
    readOnly: readOnly,
    surroundings: surroundings,
  );

  Future<void> _invokeCommand(
    skir.CapabilityId capabilityId,
    skir.DataValue payload,
  ) async {
    final result = await widget.commands.invokeCommand(
      capabilityId: capabilityId,
      payload: payload,
    );
    await handleRealmCommandResult(
      result,
      isCurrent: () => mounted,
      reload: widget.commands.reload,
      openResource: (resource) => widget.openResource?.call(resource),
      reportStatus: _binding.reportStatus,
    );
  }
}

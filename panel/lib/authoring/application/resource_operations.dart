import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "resource_operations.g.dart";

/// Resolves one complete operation set against a coherent working observation.
@riverpod
Future<skir.ResolvedResourceOperations> resourceOperations(
  Ref ref,
  AuthoringScope scope,
  skir.OperationInvocation invocation,
) async {
  ref.watch(workingAuthoringDocumentProvider(scope));
  final workspace = ref.read(realmEditingProvider(scope));
  final commands = ref.watch(authoredResourceCommandsProvider(scope));
  for (var attempt = 0; attempt < 2; attempt++) {
    final result = await commands.resolveResourceOperations(
      skir.ResolveResourceOperationsRequest(
        invocation: invocation,
        context: workspace.captureOperationContext().context,
      ),
    );
    if (!ref.mounted) {
      throw StateError("The operation observation was replaced");
    }
    switch (result) {
      case skir.ResolveResourceOperationsResult_resolvedWrapper(:final value):
        return value;
      case skir.ResolveResourceOperationsResult_staleObservationErrorWrapper():
        await workspace.refreshConfirmed();
      default:
        throw StateError(
          "Resource operations are unavailable. Refresh the Realm",
        );
    }
  }
  throw StateError("Saved resources changed again. Refresh the Realm");
}

/// Captures ownership occurrences independently of presentation widget ancestry.
skir.OperationInvocation captureResourceOperationInvocation({
  required AuthoringDocument document,
  required Iterable<skir.ResourceId> targets,
  skir.InvocationId? invocationId,
}) {
  final ids = targets.toSet().toList(growable: false);
  final parents = document.relations;
  final owners = {
    for (final resource in ids) ...parents.parents[resource] ?? const [],
  };
  final wanted = ids.toSet();
  final occurrences = <skir.LinkOccurrence>[];
  for (final link in document.links) {
    final contract = document.catalog.snapshot.relations
        .where((contract) => contract.id == link.contract)
        .firstOrNull;
    if (contract == null || !contract.ownsResources) continue;
    final firstOwns =
        contract.first.cardinality == skir.EndpointCardinality.one;
    final owner = firstOwns ? link.first : link.second;
    final child = firstOwns ? link.second : link.first;
    if (!wanted.contains(child)) continue;
    final path = firstOwns ? link.firstLocation : link.secondLocation;
    if (path == null) continue;
    occurrences.add(
      skir.LinkOccurrence(
        id: skir.LinkOccurrenceId(
          endpoint: firstOwns ? contract.first.id : contract.second.id,
          location: skir.ValueLocation(resource: owner, path: path),
        ),
        source: owner,
        target: skir.LinkTarget(
          resource: child,
          opposite: firstOwns ? link.secondLocation : link.firstLocation,
          inlet: null,
        ),
      ),
    );
  }
  return skir.OperationInvocation(
    invocationId: invocationId ?? skir.InvocationId(value: const Uuid().v4()),
    catalog: document.generation,
    targets: ids,
    origin: skir.OperationOrigin(
      container: owners.length == 1 ? owners.single : null,
      occurrences: occurrences,
    ),
  );
}

/// The client navigation entries, then the catalog operations in the order
/// the Realm resolved them: by group, then order.
List<SelectionOperation> resourceSelectionOperationsFor(
  WidgetRef ref,
  AuthoringScope scope,
  Iterable<skir.ResourceId> targets,
) {
  final document = ref.watchDocument(scope).value;
  if (document == null) return [];
  final ids = targets.toSet().toList(growable: false);
  final canMutate = ResourceOperationSurface.maybeOf(ref.context)?.canMutate;
  final navigation = [
    if (ids.length == 1)
      if (document.configurationOf(ids.single) case final configuration?
          when (canMutate?.call() ?? false) &&
              document.catalog.isWrittenInPlace(configuration))
        WriteInPlaceOperation(
          AuthoringResourceIdentifier.inScope(scope, ids.single),
        )
      else
        ResourceOpenOperation(
          AuthoringResourceIdentifier.inScope(scope, ids.single),
        ),
  ];
  final invocation = document.answer(
    (#invocation, ids.map((it) => it.value).join(" ")),
    (it) => captureResourceOperationInvocation(
      document: it,
      targets: ids,
      invocationId: skir.InvocationId(value: "operation-resolution"),
    ),
  );
  // Asking again after an edit mostly gives the same answer.
  final (:operations, :failed) = ref.watch(
    resourceOperationsProvider(scope, invocation).select(
      (resolved) => (
        operations: resolved.hasError ? null : resolved.value,
        failed: resolved.hasError,
      ),
    ),
  );
  final surround = SurroundOperation.of(
    document,
    scope,
    ids,
    canMutate: canMutate,
  );
  // The operations stay while they are read again. A row that went away would
  // end the hold of whoever is holding it.
  if (operations == null && !failed) {
    return [...navigation, ?surround, const _PendingResourceOperations()];
  }
  if (operations == null) {
    return [
      ...navigation,
      ?surround,
      const _UnavailableResourceOperation("Resource operations unavailable"),
    ];
  }
  return [
    ...navigation,
    ?surround,
    for (final operation in operations.operations)
      if (operation.availability != skir.OperationAvailability.hidden)
        ResourceSelectionOperation.create(
          scope: scope,
          invocation: invocation,
          operation: operation,
          about: _nameOf(document, ids),
          canMutate: canMutate,
          prepareAhead: _asksNothing(document, operation.definition.capability)
              ? () => ref
                    .read(preparedAheadProvider(scope))
                    .ask(
                      workspace: ref.read(realmEditingProvider(scope)),
                      commands: ref.read(
                        authoredResourceCommandsProvider(scope),
                      ),
                      capability: operation.definition.capability,
                      invocation: invocation,
                    )
              : null,
        ),
  ];
}

/// What a person is about to change, in as few words as fit beside a key.
String? _nameOf(AuthoringDocument document, List<skir.ResourceId> targets) {
  if (targets.length != 1) return "${targets.length} items";
  return document.appearanceOf(targets.single)?.name;
}

/// Whether [capability] runs without anything to fill in.
bool _asksNothing(AuthoringDocument document, skir.CapabilityId capability) =>
    document.catalog.snapshot.capabilities
        .whereType<skir.CapabilityDefinition_authoringWrapper>()
        .any(
          (it) => it.value.capabilityId == capability && it.value.input == null,
        );

/// Menu sections of resource affordances, in display order.
enum ResourceOperationMenuGroup { navigation, edit, organize, destructive }

/// Carries immutable targets into menus, inspector controls and shortcuts.
/// Every catalog operation prepares an authored edit through its capability.
class ResourceSelectionOperation extends SelectionOperation {
  const ResourceSelectionOperation({
    required this.scope,
    required this.invocation,
    required this.operation,
    this.about,
    this.prepareAhead,
    this.canMutate,
  });

  /// Binds the operation's declared shortcut, if any, to its command.
  factory ResourceSelectionOperation.create({
    required AuthoringScope scope,
    required skir.OperationInvocation invocation,
    required skir.ResolvedResourceOperation operation,
    String? about,
    VoidCallback? prepareAhead,
    bool Function()? canMutate,
  }) => switch (_commandFor(operation.definition.presentation.shortcut)) {
    final command? => _ShortcutResourceSelectionOperation(
      scope: scope,
      invocation: invocation,
      operation: operation,
      about: about,
      prepareAhead: prepareAhead,
      canMutate: canMutate,
      command: command,
    ),
    _ => ResourceSelectionOperation(
      scope: scope,
      invocation: invocation,
      operation: operation,
      about: about,
      prepareAhead: prepareAhead,
      canMutate: canMutate,
    ),
  };

  static Command? _commandFor(skir.OperationShortcut? shortcut) =>
      switch (shortcut) {
        skir.OperationShortcut.delete => ItemCommands.delete,
        skir.OperationShortcut.duplicate => ItemCommands.duplicate,
        _ => null,
      };

  final AuthoringScope scope;
  final skir.OperationInvocation invocation;
  final skir.ResolvedResourceOperation operation;

  /// The name of what it runs on.
  final String? about;

  /// Gets the edit ready while a person still holds.
  final VoidCallback? prepareAhead;
  final bool Function()? canMutate;

  ActionConsequence? get consequence => switch (operation.consequence) {
    final told? => ActionConsequence.resolved(told),
    null => null,
  };

  @override
  ButtonHold? get hold => enabled
      ? consequence?.pressHold(about: about, onStart: prepareAhead)
      : null;

  bool get destructive =>
      operation.definition.presentation.tone ==
      skir.HeaderActionTone.destructive;
  bool get enabled =>
      operation.availability == skir.OperationAvailability.enabled &&
      (canMutate?.call() ?? true);
  String? get disabledReason => !(canMutate?.call() ?? true)
      ? "This view is read only"
      : switch (operation.availability) {
          skir.OperationAvailability_disabledWrapper(:final value) => value,
          _ => null,
        };
  @override
  String get name => operation.definition.presentation.label;
  @override
  String get description => operation.definition.presentation.description;
  @override
  bool get showInInspector =>
      operation.definition.presentation.inspector !=
      skir.OperationInspector.hidden;
  @override
  bool get destroys =>
      operation.definition.presentation.group ==
      skir.OperationGroup.destructive;
  @override
  Object get menuGroup => switch (operation.definition.presentation.group) {
    skir.OperationGroup.organize => ResourceOperationMenuGroup.organize,
    skir.OperationGroup.destructive => ResourceOperationMenuGroup.destructive,
    _ => ResourceOperationMenuGroup.edit,
  };
  @override
  bool canExecuteOn(List<Selectable> selection) => true;

  /// The command that does the same from the keyboard, if any.
  Command? get command => null;

  /// Prepares the operation for the captured targets. [initialInput] seeds
  /// the input, as a drop does with the resource dropped onto; the input form
  /// opens only when the Realm needs more.
  @override
  Future<void> executeOn(WidgetRef ref, {skir.DataValue? initialInput}) async {
    if (!enabled || !ref.context.mounted) return;
    final workspace = ref.read(realmEditingProvider(scope));
    final captured = skir.OperationInvocation(
      invocationId: skir.InvocationId(value: const Uuid().v4()),
      catalog: invocation.catalog,
      targets: invocation.targets,
      origin: invocation.origin,
    );
    final runner = ResourceOperationRunner(
      ref: ref,
      context: ref.context,
      scope: scope,
      workspace: workspace,
      commands: ref.read(authoredResourceCommandsProvider(scope)),
      invocation: captured,
      label: name,
      tone: operation.definition.presentation.tone,
      canMutate: canMutate,
    );
    try {
      await runner.prepare(
        operation.definition.capability,
        captured.targets.toList(growable: false),
        initialInput,
        // Everything that shows this operation asks for the hold.
        accepted: hold == null ? null : consequence,
      );
    } finally {
      runner.dispose();
    }
  }

  @override
  MenuItem menuItem(WidgetRef ref) => MenuItem(
    label: disabledReason == null ? name : "$name ($disabledReason)",
    icon: operation.definition.presentation.icon.isEmpty
        ? null
        : Icones(operation.definition.presentation.icon),
    color: destructive || (consequence?.isForGood ?? false)
        ? ref.context.colors.contentDanger
        : null,
    command: enabled ? command : null,
    hold: hold,
    onPressed: enabled ? () => executeOn(ref) : null,
  );

  @override
  Widget inspectorButton(List<Selectable> selection) => Consumer(
    builder: (context, ref, _) => ResourceOperationButton(
      presentation: operation.definition.presentation,
      disabledReason: disabledReason,
      hold: hold,
      onInvoke: enabled ? () => executeOn(ref) : null,
    ),
  );
}

final class _ShortcutResourceSelectionOperation
    extends ResourceSelectionOperation
    implements ShortcutableOperation {
  const _ShortcutResourceSelectionOperation({
    required super.scope,
    required super.invocation,
    required super.operation,
    required this.command,
    super.about,
    super.prepareAhead,
    super.canMutate,
  });
  @override
  final Command command;
  @override
  ActionShortcut shortcutFor(List<Selectable> selection) => ActionShortcut(
    command: command,
    label: name,
    description: description,
    priority: 10,
    hold: hold,
    destructive: destructive || (consequence?.isForGood ?? false),
    onInvoke: enabled ? executeOn : (_) {},
  );
}

/// Opens the nearest surface of one resource through the SurfaceNavigator,
/// like activating it in a navigator. Runs as the main action.
final class ResourceOpenOperation extends ShortcutableOperation {
  const ResourceOpenOperation(this.resource);

  final AuthoringResourceIdentifier resource;

  @override
  String get name => "Open";
  @override
  String get description => "Open the resource where it is laid out";
  @override
  Command get command => ItemCommands.mainAction;
  @override
  Object get menuGroup => ResourceOperationMenuGroup.navigation;
  @override
  bool canExecuteOn(List<Selectable> selection) => true;
  @override
  Future<void> executeOn(WidgetRef ref) => openAuthoredResource(ref, resource);
  @override
  MenuItem menuItem(WidgetRef ref) => MenuItem(
    label: name,
    icon: const Icon(Icons.open_in_new),
    onPressed: () => executeOn(ref),
  );
  @override
  Widget inspectorButton(List<Selectable> selection) => Consumer(
    builder: (context, ref, _) => Tooltip(
      message: description,
      child: Button(
        label: name,
        icon: const Icon(Icons.open_in_new),
        strength: ButtonStrength.plain,
        size: ButtonSize.small,
        onPressed: () => executeOn(ref),
      ),
    ),
  );
}

/// Opens the nearest surface of [resource], as the Open entry does.
Future<void> openAuthoredResource(
  WidgetRef ref,
  AuthoringResourceIdentifier resource,
) async {
  await ref
      .read(realmSurfaceNavigationProvider)
      .open(resource.scope, resource.resourceId);
}

base class _UnavailableResourceOperation extends SelectionOperation {
  const _UnavailableResourceOperation(this.name);
  @override
  final String name;
  @override
  String get description => name;
  @override
  bool canExecuteOn(List<Selectable> selection) => true;
  @override
  void executeOn(WidgetRef ref) {}
  @override
  MenuItem menuItem(WidgetRef ref) => MenuItem(label: name);
  @override
  Widget inspectorButton(List<Selectable> selection) => Text(name);
}

/// Stands for what the Realm still has to resolve.
final class _PendingResourceOperations extends _UnavailableResourceOperation {
  const _PendingResourceOperations() : super("Loading operations");
  @override
  bool get isPending => true;
  @override
  Widget inspectorButton(List<Selectable> selection) => const SizedBox.shrink();
}

/// Supplies the reserved action context without reading global selection.
PortableInvocationContext resourceActionContext(
  AuthoringDocument document,
  Iterable<skir.ResourceId> resources,
) {
  final ids = resources.toList(growable: false);
  return PortableInvocationContext(
    catalogGeneration: document.generation,
    queries: PortableExpressionQueries(
      catalog: document.catalog,
      authored: document,
    ),
    bindings: {
      skir.ExpressionBindingId(
        value: "context:selection",
      ): PortableExpressionBinding(
        value: skir.DataValue.createListValue(
          items: [
            for (final (index, id) in ids.indexed)
              skir.ListItem(
                id: skir.ItemId(value: "selection:$index"),
                value: skir.DataValue.wrapStringValue(id.value),
              ),
          ],
        ),
      ),
      if (ids.length == 1)
        skir.ExpressionBindingId(
          value: "context:subject",
        ): PortableExpressionBinding(
          value: skir.DataValue.wrapStringValue(ids.single.value),
        ),
    },
  );
}

/// Supplies the invoking view's current mutation access across async prompts.
class ResourceOperationSurface extends InheritedWidget {
  const ResourceOperationSurface({
    required this.canMutate,
    required super.child,
    super.key,
  });
  final bool Function() canMutate;
  static ResourceOperationSurface? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ResourceOperationSurface>();
  @override
  bool updateShouldNotify(ResourceOperationSurface oldWidget) =>
      canMutate != oldWidget.canMutate;
}

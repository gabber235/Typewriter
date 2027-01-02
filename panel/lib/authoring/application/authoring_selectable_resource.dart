import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "authoring_selectable_resource.freezed.dart";

@freezed
abstract class AuthoringResourceIdentifier extends SelectableIdentifier
    with _$AuthoringResourceIdentifier
    implements GraphDragData {
  const factory AuthoringResourceIdentifier({
    required skir.RecordId organizationId,
    required skir.RecordId realmId,
    required skir.ResourceId resourceId,
  }) = _AuthoringResourceIdentifier;

  const AuthoringResourceIdentifier._() : super();

  factory AuthoringResourceIdentifier.inScope(
    AuthoringScope scope,
    skir.ResourceId resource,
  ) => AuthoringResourceIdentifier(
    organizationId: scope.organizationId,
    realmId: scope.realmId,
    resourceId: resource,
  );

  @override
  skir.RecordId get organizationId;
  @override
  skir.RecordId get realmId;
  @override
  skir.ResourceId get resourceId;

  AuthoringScope get scope =>
      AuthoringScope(organizationId: organizationId, realmId: realmId);

  @override
  String get id => resourceId.value;

  @override
  GraphIdentifier get graphId => GraphIdentifier(resourceId.value);

  @override
  AsyncValue<Selectable> create(Ref ref) {
    final source = ref.watchDocument(scope);
    if (source.mapUnready<Selectable>() case final pending?) return pending;
    final document = source.requireValue;
    final workspace = ref.watch(realmEditingProvider(scope));
    final commands = ref.watch(authoredResourceCommandsProvider(scope));
    final configuration = document.configurationOf(resourceId);
    final appearance = document.appearanceOf(resourceId);
    if (configuration == null || appearance == null) {
      return AsyncError(SelectableNotFoundException(this), StackTrace.current);
    }
    return AsyncData(
      AuthoringSelectableResource(
        id: this,
        configuration: configuration,
        appearance: appearance,
        workspace: workspace,
        commands: commands,
      ),
    );
  }
}

final class AuthoringSelectableResource
    extends InspectableSelectable<AuthoringResourceIdentifier> {
  const AuthoringSelectableResource({
    required this.id,
    required this.configuration,
    required this.appearance,
    required this.workspace,
    required this.commands,
  });

  @override
  final AuthoringResourceIdentifier id;
  final skir.TypeSelection configuration;

  /// How the resource names and marks itself, from its declared display.
  final skir.ResourceAppearance appearance;
  final RealmEditing workspace;
  final AuthoredResourceCommands commands;

  @override
  String get name => appearance.name;

  @override
  List<SelectionCapability> get capabilities => const [];

  @override
  bool get hasInspection => workspace.document.catalog.selectPresentation(
    configuration,
    skir.PresentationRole.inspector,
  ) is! MissingEditorPresentation;

  /// The side inspector knows the routed resource, so `active_resource` and
  /// the routed member state reach it as they reach the main surface.
  @override
  InspectionContent buildInspection(
    InspectionBindingScope owners,
  ) => InspectionContent(
    header: ResourceInspectionHeader(
      scope: id.scope,
      resources: [id.resourceId],
    ),
    body: Consumer(
      key: ValueKey((id.resourceId, skir.PresentationRole.inspector)),
      builder: (context, ref, _) => PresentationEnvironment(
        host: HostContext(titledField: _titledField)
            .within(PresentationEnvironment.hostOf(context)),
        child: FindFieldKey(
          scope: id.scope,
          resource: id.resourceId,
          child: AuthoredResourceInspection(
            resource: id.resourceId,
            workspace: workspace,
            commands: commands,
            routedResource: ref.watch(routedResourceProvider(id.scope)),
            conflictShownElsewhere:
                ref.watch(routedResourceProvider(id.scope)) == id.resourceId &&
                ref.watch(showsSideInspectorProvider(id.scope)),
            openResource: (target) =>
                ref.read(realmSurfaceNavigationProvider).open(id.scope, target),
          ),
        ),
      ),
    ),
  );

  @override
  InspectionContent? buildSharedInspection(
    List<InspectableSelectable> selection,
  ) {
    final resources = selection.whereType<AuthoringSelectableResource>();
    if (resources.length != selection.length ||
        resources.any((it) => it.id.scope != id.scope)) {
      return null;
    }
    final chosen = [for (final it in resources) it.id.resourceId];
    return InspectionContent(
      header: ResourceInspectionHeader(scope: id.scope, resources: chosen),
      body: Consumer(
        key: ValueKey(EqualUnmodifiableListView(chosen)),
        builder: (context, ref, _) => SeveralResourcesInspection(
          resources: chosen,
          workspace: workspace,
          commands: commands,
          openResource: (target) =>
              ref.read(realmSurfaceNavigationProvider).open(id.scope, target),
        ),
      ),
    );
  }

  /// One with the same looks is the same selection, so an edit of anything
  /// else leaves alone who shows what is selected.
  @override
  bool operator ==(Object other) =>
      other is AuthoringSelectableResource &&
      other.id == id &&
      other.configuration == configuration &&
      other.appearance == appearance &&
      identical(other.workspace, workspace) &&
      identical(other.commands, commands);

  @override
  int get hashCode => Object.hash(id, configuration, appearance);

  /// The name, which the header shows and changes.
  skir.ValueLocation? get _titledField => switch (workspace.document.catalog
      .nameFieldOf(configuration)) {
    final field? => skir.ValueLocation(resource: id.resourceId, path: field),
    null => null,
  };
}

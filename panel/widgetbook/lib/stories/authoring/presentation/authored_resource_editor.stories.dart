import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/stories/authoring/presentation/realm_story.dart";
import "package:widgetbook_workspace/support/story.dart";

@widgetbook.UseCase(
  name: "Resource inspector",
  type: AuthoredResourceInspection,
  path: "Inspector/Whole inspector",
)
Widget authoredResourceEditorUseCase(BuildContext context) {
  final title = context.knobs.object.segmented(
    label: "Title",
    options: const ["Filled", "Unfinished"],
    initialOption: "Filled",
  );
  final message = messageFixture(unfilled: title == "Unfinished");
  return Story(
    [
      signedIn(ada, organization: acme),
      realmServing(message.draft.toDocument()),
      ...context.knobs.traits("Saves", {
        "Confirmed": const [],
        "Held by the Realm": const [heldSaves],
      }),
    ],
    at: PanelLocation.component(
      SizedBox(
        width: 520,
        child: RealmEditingScene(
          builder: (context, workspace, commands) => AuthoredResourceInspection(
            resource: message.resource,
            workspace: workspace,
            commands: commands,
            commitPolicy: EditorCommitPolicy.applyResource,
          ),
        ),
      ),
    ),
  );
}

/// A Realm of one quest message with a text title.
({skir.ResourceId resource, AuthoringEdit draft}) messageFixture({
  bool unfilled = false,
}) {
  final generation = skir.CatalogGeneration(value: "catalog:widgetbook");
  final definition = skir.TypeDefinitionId(
    typeId: skir.TypeId.wrapQualified(
      skir.QualifiedTypeId(namespace: "widgetbook", name: "Message"),
    ),
    revision: 1,
  );
  final presentationId = skir.PresentationId(
    namespace: "widgetbook",
    name: "message.inspector",
  );
  final target = skir.PresentationTarget.createNamed(
    definition: definition,
    arguments: const [],
  );
  final checked = CheckedEditorCatalog(
    skir.EditorCatalog(
      chainInputs: skir.ChainInputs.defaultInstance,
      reuse: skir.ReuseTypes.defaultInstance,
      resourceDisplays: const [],
      resourceOperations: const [],
      generation: generation,
      types: [
        skir.PublishedType(
          name: "",
          extension_: "",
          searchKey: null,
          placementField: null,
          display: defaultTypeDisplay(""),
          definition: skir.TypeDefinition(
            id: definition,
            parameters: const [],
            representation: skir.RepresentationTemplate.createRecord(
              fields: [
                skir.FieldDeclaration(
                  owner: skir.FieldOwner(definition: definition, name: "title"),
                  type: skir.TypeTemplate.wrapScalar(skir.ScalarKind.text),
                  overrides: const [],
                  fallback: null,
                ),
              ],
              form: skir.RecordForm.concrete,
            ),
            parents: const [],
          ),
          status: skir.DeclarationStatus.ready,
          effectiveFields: [
            skir.EffectiveFieldTemplate(
              key: "title",
              owner: skir.FieldOwner(definition: definition, name: "title"),
              type: skir.TypeTemplate.wrapScalar(skir.ScalarKind.text),
              rules: const [],
            ),
          ],
          ancestorTemplates: const [],
        ),
      ],
      relations: const [],
      realmRoot: skir.TypeDefinitionId.defaultInstance,
      gameValue: skir.TypeDefinitionId.defaultInstance,
      presentations: [
        skir.PresentationDescriptor(
          pieces: false,
          id: presentationId,
          owner: skir.DeclarationOwner.defaultInstance,
          target: target,
          roles: [skir.PresentationRole.inspector],
          priority: 0,
        ),
      ],
      presentationMaterials: [
        skir.PresentationMaterial(
          inheritableNodes: const [],

          provider: presentationId,
          target: target,
          role: skir.PresentationRole.inspector,
          layout: skir.PresentationNode(
            nodeId: "message.title",
            properties: skir.PresentationProperties.defaultInstance,
            element: skir.PresentationElement.createTextInput(
              control: skir.BoundControl(
                binding: skir.BindingRef(
                  bindingId: configuredValueBindingId,
                  path: skir.ValuePath(
                    segments: [skir.PathSegment.createField(name: "title")],
                  ),
                ),
                label: skir.ExpressionNode.wrapLiteral(
                  skir.DataValue.wrapStringValue("Title"),
                ),
                description: null,
                prefix: null,
                semanticLabel: null,
              ),
              appearance: null,
              content: null,
              entry: null,
              mappings: null,
              options: skir.TextEditingOptions.defaultInstance,
            ),
            header: null,
          ),
          dependencies: skir.PresentationDependencies.defaultInstance,
          subject: skir.TypeTemplate.createNamed(
            definition: definition,
            arguments: const [],
          ),
        ),
      ],
      configuration: const [],
      diagnostics: const [],

      endpointBindings: const [],
      capabilities: const [],
      recommendations: const [],
      roleFallbacks: const [],
    ),
  );
  final resource = skir.ResourceId(value: "message:widgetbook");
  final record = skir.AuthoringRecord(
    types: const [],
    configuration: skir.TypeSelection(
      definition: definition,
      arguments: const [],
    ),
    fields: [
      skir.FieldValue(
        name: "title",
        value: unfilled
            ? skir.DataValue.unfilled
            : skir.DataValue.wrapStringValue("Quest objective"),
      ),
    ],
  );
  return (
    resource: resource,
    draft: AuthoringEdit(
      generation: generation,
      resources: [skir.AuthoringResource(id: resource, content: record)],
      links: const [],
      catalog: checked,
    ),
  );
}

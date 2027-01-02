import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";

/// A style the section offers for a new shared configuration.
skir.InspectorSection newConfigurationSection(skir.NamedTypeUse style) =>
    skir.InspectorSection(
      id: skir.InspectorSectionId(
        part_: skir.PresentationPartId(
          owner: testTypeId("Configurations"),
          name: "styles",
        ),
        subjectType: style,
      ),
      writer: skir.InspectorWriter.newConfiguration,
      sources: const [],
      local: null,
      fields: const [],
    );

/// What a value reads as: an override of [shared] while there is a raid, in the
/// book [subject], and what is saved below it.
skir.InspectorSection _layeredSection(InspectorFixture of) =>
    skir.InspectorSection(
      id: skir.InspectorSectionId(
        part_: skir.PresentationPartId(
          owner: testTypeId("Override"),
          name: "layers",
        ),
        subjectType: typeUse("Speech"),
      ),
      writer: skir.InspectorWriter.readOnly,
      sources: [of.shared],
      local: null,
      fields: [
        skir.InspectorField(
          path: editorRootPath.field("value"),
          type: skir.TypeUse.wrapScalar(skir.ScalarKind.text),
          expandable: false,
          canPin: false,
          layers: [
            skir.InspectorLayer(
              at: skir.ValueLocation(resource: of.shared, path: of.path),
              value: textValue("Halt"),
              during: textValue("raid"),
              book: of.subject,
              owner: null,
            ),
            skir.InspectorLayer(
              at: skir.ValueLocation(resource: of.subject, path: of.path),
              value: textValue("Welcome"),
              during: null,
              book: null,
              owner: null,
            ),
          ],
        ),
      ],
    );

/// A message with a shared prefix. Its local override lives on a separate resource.
final class InspectorFixture extends Trait {
  InspectorFixture({
    this.applied = true,
    this.nested = false,
    this.layered = false,
    this.unused = const [],
  });

  final bool applied;

  /// The kinds of configuration that nothing sets yet, next to `Dialogue`.
  final List<String> unused;

  /// Whether the inspector tells every layer of a value instead of what a shared
  /// configuration sets.
  final bool layered;
  final subject = skir.ResourceId(value: "message:gate");
  final local = skir.ResourceId(value: "style:gate");
  final shared = skir.ResourceId(value: "style:realm");
  final bool nested;
  final section = skir.ResourceId(value: "configurations");
  skir.ValuePath get path =>
      (nested ? editorRootPath.field("speech") : editorRootPath).field(
        "prefix",
      );

  @override
  Slot get slot => Slot.realm;
  @override
  String get description => "Message inspector";

  @override
  void applyTo(WorldBuilder world) {
    final sets = valueAt(section, ["sets"]);
    final item = skir.ListItem(
      id: skir.ItemId(value: "local"),
      value: skir.DataValue.createLink(
        endpoint: skir.EndpointId(value: "configurations.sets"),
        target: skir.LinkTarget(resource: local, opposite: null, inlet: null),
      ),
    );
    skir.AuthoringRecord style(skir.DataValue prefix) => authoredRecord(local, {
      if (nested)
        "speech": typedValue(
          "Speech",
          skir.DataValue.createRecord(
            fields: [skir.FieldValue(name: "prefix", value: prefix)],
          ),
        )
      else
        "prefix": prefix,
    }, type: typeUse("Dialogue")).content;
    // The realm has an inspector for every configuration.
    final look = inspectorDescriptor("dialogue", testTypeId("Dialogue"));
    final catalog = CheckedEditorCatalog(
      (authoredCatalog(
              [
                declaredRecord(
                  "Message",
                  fields: {"title": skir.ScalarKind.text},
                ),
                declaredRecord(
                  "Dialogue",
                  fields: {
                    if (nested)
                      "speech": "Speech"
                    else
                      "prefix": skir.ScalarKind.text,
                  },
                ),
                for (final kind in unused)
                  declaredRecord(
                    kind,
                    fields: {
                      "${kind.toLowerCase()} style": skir.ScalarKind.text,
                    },
                  ),
                declaredRecord(
                  "Speech",
                  fields: {"prefix": skir.ScalarKind.text},
                ),
                declaredRecord("Configurations", fields: {"sets": "Sets"}),
                declaredCollection("Sets", "SetLink"),
                declaredLink(
                  "SetLink",
                  endpoint: "configurations.sets",
                  target: "Dialogue",
                ),
              ],
              relations: [
                declaredRelation(
                  "configurations.sets",
                  endpointOf(
                    "configurations.sets",
                    "Configurations",
                    cardinality: skir.EndpointCardinality.many,
                  ),
                  endpointOf("set.section", "Dialogue"),
                ),
              ],
              endpoints: [
                endpointBinding(
                  "configurations.sets",
                  resource: "Configurations",
                  path: ["sets", skir.FieldPatternSegment.items],
                  target: "Dialogue",
                ),
              ],
            ).snapshot.toMutable()
            ..presentations = [look]
            ..presentationMaterials = [
              inspectorMaterial(look, [
                presentationNode(
                  "remaining",
                  skir.PresentationElement.wrapRemainingFields(
                    skir.RemainingFieldsElement.defaultInstance,
                  ),
                ),
              ]),
            ])
          .toFrozen(),
    );
    final document = authoredDoc([
      authoredRecord(subject, {
        "title": textValue("At the gate"),
      }, type: typeUse("Message")),
      authoredRecord(section, {
        "sets": typedValue(
          "Sets",
          skir.DataValue.createListValue(items: [if (nested) item]),
        ),
      }, type: typeUse("Configurations")),
      if (nested)
        skir.AuthoringResource(id: local, content: style(textValue("Local"))),
      if (applied)
        skir.AuthoringResource(
          id: shared,
          content: style(textValue("Welcome")),
        ),
    ], catalog: catalog).document;
    world.realm = RealmSeed(name: "Main", saved: document);
    world.onStart((started) {
      final realm = started.requireRealm;
      AuthoringDocument working(skir.OperationWorkingContext context) =>
          realm.document.copyWith(
            entries: {
              for (final entry in realm.document.entries.entries)
                if (!context.overlay.removals.contains(entry.key))
                  entry.key: entry.value,
              for (final item in context.overlay.upserts)
                item.resource: skir.AuthoringResource(
                  id: item.resource,
                  content: item.content,
                ),
            },
          );
      final at = skir.ValueLocation(resource: local, path: path);
      realm.answerInspection = (request) async {
        if (request.subject == section) {
          return skir.InspectResourceResult.createResolved(
            revision: request.revision,
            sections: [newConfigurationSection(typeUse("Dialogue"))],
          );
        }
        if (layered) {
          return skir.InspectResourceResult.createResolved(
            revision: request.revision,
            sections: [_layeredSection(this)],
          );
        }
        final record = working(request.context).resource(local);
        final override = nested
            ? record?.authoredField("speech")?.authoredField("prefix")
            : record?.authoredField("prefix");
        return skir.InspectResourceResult.createResolved(
          revision: request.revision,
          sections: [
            skir.InspectorSection(
              id: skir.InspectorSectionId(
                part_: skir.PresentationPartId(
                  owner: testTypeId("Configurations"),
                  name: "styles",
                ),
                subjectType: typeUse("Dialogue"),
              ),
              writer: skir.InspectorWriter.configuration,
              sources: [if (override != null) local, if (applied) shared],
              local: override == null ? null : local,
              fields: [
                if (nested && request.expand == null)
                  skir.InspectorField(
                    path: editorRootPath.field("speech"),
                    type: skir.TypeUse.wrapNamed(typeUse("Speech")),
                    expandable: true,
                    canPin: false,
                    layers: const [],
                  )
                else
                  skir.InspectorField(
                    path: path,
                    type: skir.TypeUse.wrapScalar(skir.ScalarKind.text),
                    expandable: false,
                    canPin: override == null,
                    layers: [
                      if (override != null)
                        skir.InspectorLayer(
                          at: at,
                          value: override,
                          during: null,
                          book: null,
                          owner: null,
                        ),
                      if (applied)
                        skir.InspectorLayer(
                          at: skir.ValueLocation(resource: shared, path: path),
                          value: textValue("Welcome"),
                          during: null,
                          book: null,
                          owner: null,
                        ),
                      skir.InspectorLayer(
                        at: null,
                        value: textValue("Hello"),
                        during: null,
                        book: null,
                        owner: null,
                      ),
                    ],
                  ),
              ],
            ),
            for (final kind in unused)
              skir.InspectorSection(
                id: skir.InspectorSectionId(
                  part_: skir.PresentationPartId(
                    owner: testTypeId("Configurations"),
                    name: "styles",
                  ),
                  subjectType: typeUse(kind),
                ),
                writer: skir.InspectorWriter.configuration,
                sources: const [],
                local: null,
                fields: [
                  skir.InspectorField(
                    path: editorRootPath.field("${kind.toLowerCase()} style"),
                    type: skir.TypeUse.wrapScalar(skir.ScalarKind.text),
                    expandable: false,
                    canPin: false,
                    layers: const [],
                  ),
                ],
              ),
          ],
        );
      };
      realm.answerPrepareAction = (request) async {
        final change =
            (request.action as skir.AuthoringAction_configurationWrapper).value;
        final creates = change.change is skir.ConfigurationChange_newSetWrapper;
        if (request.invocation.targets.single !=
                (creates ? section : subject) ||
            change.field != (creates ? editorRootPath : path) ||
            change.style != typeUse("Dialogue")) {
          throw StateError("Unknown override");
        }
        final edit = AuthoringEdit.fromDocument(working(request.context));
        switch (change.change) {
          case skir.ConfigurationChange_pinWrapper(:final value):
          case skir.ConfigurationChange_setWrapper(:final value):
            if (edit.resource(local) == null) {
              edit.create(local, style(value));
              edit.insert(sets, null, item);
            } else {
              edit.set(at, value);
            }
          case skir.ConfigurationChange_newSetWrapper(:final value):
            edit.create(local, style(textValue(value.name)));
            edit.insert(sets, null, item);
          case skir.ConfigurationChange.unset:
            edit.remove(sets, item.id);
            edit.delete(local);
          default:
            throw StateError("Unknown change");
        }
        return skir.AuthoringActionResult.createPreview(
          invocationId: request.invocation.invocationId,
          inputRevision: request.inputRevision,
          edit: edit.prepare(),
          consequence: null,
          selection: skir.OperationSelectionEffect.unchanged,
        );
      };
    });
  }
}

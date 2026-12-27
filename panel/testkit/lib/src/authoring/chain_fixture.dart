import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/src/authoring/application/catalog_fixtures.dart";
import "package:typewriter_testkit/src/authoring/document_builder.dart";
import "package:typewriter_testkit/src/authoring/formula_fixture.dart";
import "package:typewriter_testkit/src/shared/editors/presentation/compiled_sdk_control_fixture.dart";
import "package:typewriter_testkit/src/shared/editors/presentation/inherited_inspector_layout_fixture.dart";
import "package:typewriter_testkit/src/shared/editors/presentation_builders.dart";
import "package:typewriter_testkit/src/shared/portable/presentation_catalog.dart";
import "package:typewriter_testkit/src/shared/portable/values.dart";

/// One link of a [ChainFixture]: it leads to the entry named [to], always or
/// only when the formula [condition] is true. It fills in the inputs named by
/// [values], each with a formula.
final class ChainLink {
  const ChainLink(this.to, {this.condition, this.values = const {}});

  final String to;
  final String? condition;
  final Map<String, String> values;
}

/// A page that shows its entries as a graph, where each entry stores its
/// `triggers` as the link records the engine uses: where the link leads and the
/// condition it has. Deleting an entry takes the records that lead to it along.
/// The entries named in [ChainFixture.inputs] ask their links for values.
///
/// ```dart
/// final chain = ChainFixture({
///   "Smith": [ChainLink("Buy", condition: "coins >= 100"), ChainLink("Buy")],
///   "Buy": [],
/// });
/// final panel = await tester.pumpPanel(adaServing(chain.document));
/// await panel.openSurface(chain.page);
/// ```
final class ChainFixture {
  ChainFixture(this.entries, {this.inputs = const {}});

  /// The links each entry stores, by the name of the entry.
  final Map<String, List<ChainLink>> entries;

  /// The type of each input, by its name, by the name of the entry it is of.
  final Map<String, Map<String, skir.TypeUse>> inputs;

  final page = skir.ResourceId(value: "page:chain");
  final relation = skir.RelationId(value: "triggers");

  /// The entry named [name].
  skir.ResourceId entry(String name) => skir.ResourceId(value: "entry:$name");

  /// The list the entry named [name] stores its links in.
  skir.ValueLocation triggersOf(String name) =>
      valueAt(entry(name), ["triggers"]);

  /// Where the link at [index] of the entry named [name] is stored.
  skir.ValueLocation linkOf(String name, int index) =>
      linkAt(name, _itemId(index));

  /// Where the link the entry named [name] stores in [item] is.
  skir.ValueLocation linkAt(String name, skir.ItemId item) {
    final list = triggersOf(name);
    return skir.ValueLocation(
      resource: list.resource,
      path: skir.ValuePath(
        segments: [
          ...list.path.segments,
          skir.PathSegment.createItem(id: item),
          skir.PathSegment.createField(name: "to"),
        ],
      ),
    );
  }

  /// The list the entry named [name] stores its inputs in.
  skir.ValueLocation inputsOf(String name) => skir.ValueLocation(
    resource: entry(name),
    path: editorRootPath.field("inputs"),
  );

  /// What the inputs of an entry are remembered by: their item in its list.
  skir.ItemId inputId(String name) => skir.ItemId(value: "input:$name");

  /// Where the link [index] of the entry named [name] is stored whole.
  skir.ValueLocation recordOf(String name, int index) {
    final list = triggersOf(name);
    return skir.ValueLocation(
      resource: list.resource,
      path: skir.ValuePath(
        segments: [
          ...list.path.segments,
          skir.PathSegment.createItem(id: _itemId(index)),
        ],
      ),
    );
  }

  /// The link records the entry named [name] stores in [document].
  List<skir.ListItem> itemsOf(AuthoringDocument document, String name) =>
      switch (document.read(triggersOf(name))) {
        PortablePathValue(:final value) => [...?value.authoredItems],
        PortablePathUnavailable(:final message) => throw StateError(message),
      };

  static final _boolean = skir.TypeUse.wrapScalar(skir.ScalarKind.boolean);

  /// The catalog that types the page, its entries and their links.
  late final CheckedEditorCatalog catalog = _catalog();

  /// The saved document of the page and its entries.
  late final AuthoringDocument document = authoredDoc(
    [
      authoredRecord(page, {
        "elements": typedValue(
          "Elements",
          skir.DataValue.createListValue(
            items: [
              for (final name in entries.keys)
                skir.ListItem(
                  id: skir.ItemId(value: name),
                  value: _link("ElementRef", "page.elements", entry(name)),
                ),
            ],
          ),
        ),
      }, type: typeUse("Page")),
      for (final (index, MapEntry(key: name, value: links))
          in entries.entries.indexed)
        authoredRecord(entry(name), {
          "name": textValue(name),
          "page": _link("PageRef", "entry.page", page),
          "inputs": typedValue(
            "Inputs",
            skir.DataValue.createListValue(
              items: [
                for (final MapEntry(key: input, value: type) in _typesOf(
                  name,
                ).entries)
                  skir.ListItem(
                    id: inputId(input),
                    value: namedRecordOf(
                      skir.NamedTypeUse(
                        definition: entryInputDefinition,
                        arguments: const [],
                      ),
                      {
                        "name": textValue(input),
                        "type": skir.DataValue.wrapTypeUse(type),
                      },
                    ),
                  ),
              ],
            ),
          ),
          "triggers": typedValue(
            "Triggers",
            skir.DataValue.createListValue(
              items: [
                for (final (index, link) in links.indexed)
                  skir.ListItem(id: _itemId(index), value: _record(link)),
              ],
            ),
          ),
          "placement": Placement.graph(
            // Every other entry sits lower, so a link past the next entry does
            // not run behind it.
            x: index * 5,
            y: index.isOdd ? 0 : index * 2,
            width: 3,
            height: 2,
          ).toAuthoredValue(),
        }, type: typeUse("Entry")),
    ],
    links: [
      for (final name in entries.keys)
        skir.LinkProjection(
          contract: skir.RelationId(value: "page"),
          first: page,
          second: entry(name),
          firstLocation: skir.ValuePath(
            segments: [
              skir.PathSegment.createField(name: "elements"),
              skir.PathSegment.createItem(id: skir.ItemId(value: name)),
            ],
          ),
          secondLocation: editorRootPath.field("page"),
        ),
      for (final MapEntry(key: name, value: links) in entries.entries)
        for (final (index, link) in links.indexed)
          skir.LinkProjection(
            contract: relation,
            first: entry(name),
            second: entry(link.to),
            firstLocation: linkOf(name, index).path,
            secondLocation: null,
          ),
    ],
    catalog: catalog,
  ).document;

  Map<String, skir.TypeUse> _typesOf(String name) => inputs[name] ?? const {};

  skir.ItemId _itemId(int index) => skir.ItemId(value: "link:$index");

  skir.DataValue _link(String type, String endpoint, skir.ResourceId target) =>
      typedValue(
        type,
        skir.DataValue.createLink(
          endpoint: skir.EndpointId(value: endpoint),
          target: skir.LinkTarget(resource: target, opposite: null),
        ),
      );

  skir.DataValue _record(ChainLink link) => namedRecordOf(
    skir.NamedTypeUse(definition: chainLinkDefinition, arguments: const []),
    {
      "to": _link("TriggerRef", "trigger.source", entry(link.to)),
      "condition": switch (link.condition) {
        null => plainChainVar(_boolean, skir.DataValue.wrapBoolean(true)),
        final source => chainFormula(_boolean, source),
      },
      "values": typedValue(
        "Values",
        skir.DataValue.createListValue(
          items: [
            for (final MapEntry(key: input, value: source)
                in link.values.entries)
              skir.ListItem(
                id: inputId(input),
                value: _filled(input, _typesOf(link.to)[input]!, source),
              ),
          ],
        ),
      ),
    },
  );

  skir.DataValue _filled(String input, skir.TypeUse type, String source) =>
      namedRecordOf(
        skir.NamedTypeUse(definition: inputValueDefinition, arguments: [type]),
        {
          "input": textValue(inputId(input).value),
          "value": chainFormula(type, source),
        },
      );

  CheckedEditorCatalog _catalog() {
    final pageType = typeUse("Page").definition;
    final surface = skir.PresentationId(namespace: "test", name: "page.graph");
    final entryItem = skir.PresentationId(namespace: "test", name: "entry");
    final inspector = inspectorDescriptor(
      "entry.inspector",
      typeUse("Entry").definition,
    );
    final name = inputExpression(configuredValueBindingId, field: "name");
    final link = skir.PresentationId(namespace: "test", name: "link");
    return CheckedEditorCatalog(
      (authoredCatalog(
              [
                ...formulaTypes,
                declaredGraphPlacement(),
                declaredRecord("Page", fields: {"elements": "Elements"}),
                declaredCollection("Elements", "ElementRef"),
                declaredLink(
                  "ElementRef",
                  endpoint: "page.elements",
                  target: "Entry",
                ),
                declaredRecord(
                  "Entry",
                  fields: {
                    "name": skir.ScalarKind.text,
                    "page": "PageRef",
                    "inputs": "Inputs",
                    "triggers": "Triggers",
                    "placement": graphPlacementTypeRef,
                  },
                  placementField: editorRootPath.field("placement"),
                ),
                declaredLink("PageRef", endpoint: "entry.page", target: "Page"),
                declaredCollection("Triggers", chainLinkDefinition),
                declaredRecord(
                  chainLinkDefinition,
                  fields: {
                    "to": "TriggerRef",
                    "condition": skir.TypeUse.wrapNamed(chainVar(_boolean))
                        .portableTemplate,
                    "values": "Values",
                  },
                  fallbacks: {
                    "condition": plainChainVar(
                      _boolean,
                      skir.DataValue.wrapBoolean(true),
                    ),
                  },
                ),
                declaredCollection("Inputs", entryInputDefinition),
                declaredRecord(
                  entryInputDefinition,
                  fields: {
                    "name": skir.ScalarKind.text,
                    "type": skir.ScalarKind.type,
                  },
                ),
                declaredCollection("Values", "FilledInput"),
                declaredRecord(
                  "FilledInput",
                  fields: {"input": skir.ScalarKind.text},
                  open: true,
                ),
                inputValueType,
                declaredLink(
                  "TriggerRef",
                  endpoint: "trigger.source",
                  target: "Entry",
                ),
              ],
              relations: [
                declaredRelation(
                  "page",
                  endpointOf(
                    "page.elements",
                    "Page",
                    cardinality: skir.EndpointCardinality.many,
                    onDelete: skir.RelationDeletePolicy.cascade,
                  ),
                  endpointOf("entry.page", "Entry"),
                  families: [skir.resourceOwnershipFamily],
                ),
                declaredRelation(
                  relation.value,
                  endpointOf(
                    "trigger.source",
                    "Entry",
                    cardinality: skir.EndpointCardinality.many,
                  ),
                  endpointOf(
                    "trigger.target",
                    "Entry",
                    cardinality: skir.EndpointCardinality.many,
                    onDelete: skir.RelationDeletePolicy.remove,
                  ),
                ),
              ],
              endpoints: [
                endpointBinding(
                  "page.elements",
                  resource: "Page",
                  path: ["elements", skir.FieldPatternSegment.items],
                  target: "Entry",
                ),
                endpointBinding(
                  "entry.page",
                  resource: "Entry",
                  path: ["page"],
                  target: "Page",
                ),
                endpointBinding(
                  "trigger.source",
                  resource: "Entry",
                  path: ["triggers", skir.FieldPatternSegment.items, "to"],
                  target: "Entry",
                ),
              ],
            ).snapshot.toMutable()
            ..resourceDisplays = [
              for (final display in compiledSdkControlCatalog.resourceDisplays)
                if (display.target == skir.ResourceMatch.anyResource)
                  (display.toMutable()..label = name).toFrozen(),
            ]
            ..presentations = [
              typePresentation(surface, pageType, [
                skir.PresentationRole.workspace,
              ]),
              typePresentation(entryItem, typeUse("Entry").definition, [
                skir.PresentationRole.item,
              ]),
              inspector,
              typePresentation(link, chainLinkDefinition, [
                skir.PresentationRole.inspector,
              ]),
            ]
            ..presentationMaterials = [
              typeMaterial(
                surface,
                pageType,
                skir.PresentationRole.workspace,
                elementsGraphNode("page.graph", typeTemplateOf("ElementRef")),
              ),
              typeMaterial(
                entryItem,
                typeUse("Entry").definition,
                skir.PresentationRole.item,
                presentationText("entry.name", name),
              ),
              typeMaterial(
                link,
                chainLinkDefinition,
                skir.PresentationRole.inspector,
                presentationColumn("link", [
                  inspectorLayoutRemainder(
                    "link.fields",
                    excludedFields: const [linkValuesField],
                  ),
                  presentationSlot("link.inputs", linkInputsSlot),
                ]),
              ),
              inspectorMaterial(inspector, [
                presentationNode(
                  "entry.fields",
                  skir.PresentationElement.wrapRemainingFields(
                    skir.RemainingFieldsElement.defaultInstance,
                  ),
                ),
              ]),
            ])
          .toFrozen(),
    );
  }
}

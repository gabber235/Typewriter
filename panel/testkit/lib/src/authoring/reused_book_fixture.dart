import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/src/authoring/application/catalog_fixtures.dart";
import "package:typewriter_testkit/src/authoring/document_builder.dart";
import "package:typewriter_testkit/src/shared/editors/catalog_fixture.dart";
import "package:typewriter_testkit/src/shared/editors/presentation/compiled_sdk_control_fixture.dart";
import "package:typewriter_testkit/src/shared/editors/presentation_builders.dart";
import "package:typewriter_testkit/src/shared/portable/presentation_catalog.dart";
import "package:typewriter_testkit/src/shared/portable/values.dart";

/// A book `Gate` with a page that defines `width` and has the inlet `open it`,
/// which leads to its `Chime`, and the outlet `opened`. The page `Town` of
/// another book holds a use of it for each name in [uses], with what that use
/// fills in for `width`, or null where it leaves that open. `Bell`, on the page
/// `Square` of that other book, leads to the inlet of the first use.
///
/// ```dart
/// final gate = ReusedBookFixture({"north": "9", "south": null});
/// expect(gate.document.usesOf(gate.book), hasLength(2));
/// ```
final class ReusedBookFixture {
  ReusedBookFixture(this.uses, {this.required = false, this.asked = true});

  final Map<String, String?> uses;

  /// Whether each use has to fill in `width`.
  final bool required;

  /// Whether `Gate` lets each use fill in `width` already.
  final bool asked;

  final book = skir.ResourceId(value: "book:gate");
  final page = skir.ResourceId(value: "page:gate");
  final width = skir.ResourceId(value: "definition:width");
  final inlet = skir.ResourceId(value: "inlet:open");
  final outlet = skir.ResourceId(value: "outlet:opened");
  final town = skir.ResourceId(value: "book:town");
  final townPage = skir.ResourceId(value: "page:town");
  final square = skir.ResourceId(value: "page:square");
  final bell = skir.ResourceId(value: "entry:Bell");
  final chime = skir.ResourceId(value: "entry:Chime");

  skir.ResourceId use(String name) => skir.ResourceId(value: "use:$name");

  /// The list of what each use fills in, as the book stores it.
  skir.ValueLocation get filled => valueAt(book, ["reuse", "filled"]);

  /// The item of `width` in [filled].
  final fill = skir.ItemId(value: "width");

  /// Whether each use has to fill in `width`, as the book stores it.
  skir.ValueLocation get requiredAt => skir.ValueLocation(
    resource: book,
    path: skir.ValuePath(
      segments: [
        ...filled.path.segments,
        skir.PathSegment.createItem(id: fill),
        skir.PathSegment.createField(name: "required"),
      ],
    ),
  );

  /// The item by which the book lets each use fill in `width`.
  late final asks = skir.ListItem(id: fill, value: _fill());

  /// What the book stores for `width` in [filled].
  skir.DataValue _fill() => namedRecordOf(typeUse("Fill"), {
    "entry": _link("FillRef", "fill.entry", width),
    "required": skir.DataValue.wrapBoolean(required),
  });

  late final CheckedEditorCatalog catalog = _catalog();

  late final AuthoringDocument document = authoredDoc(
    [
      _book(book, "Gate", "Reusable", {
        "filled": typedValue(
          "Fills",
          skir.DataValue.createListValue(items: [if (asked) asks]),
        ),
      }),
      _book(town, "Town", "Once", const {}),
      _page(page, "Gate", book, [width, chime]),
      _page(townPage, "Town", town, [for (final name in uses.keys) use(name)]),
      _page(square, "Square", town, [bell]),
      authoredRecord(width, {
        "name": textValue("width"),
        "page": _link("PageRef", "entry.page", page),
        "value": textValue("3"),
        "placement": _placed(0),
      }, type: typeUse("Definition")),
      authoredRecord(inlet, {
        "name": textValue("open it"),
        "book": _link("BookRef", "point.book", book),
        "page": _link("PointPageRef", "point.page", page),
        "leadsTo": _link("LeadsRef", "inlet.leadsTo", chime),
        "placement": _placed(2),
      }, type: typeUse("Inlet")),
      authoredRecord(outlet, {
        "name": textValue("opened"),
        "book": _link("BookRef", "point.book", book),
        "page": _link("PointPageRef", "point.page", page),
        "connects": skir.DataValue.null_,
        "placement": _placed(3),
        "required": skir.DataValue.wrapBoolean(false),
      }, type: typeUse("Outlet")),
      for (final (index, MapEntry(key: name, value: filled))
          in uses.entries.indexed)
        authoredRecord(use(name), {
          "name": textValue(name),
          "page": _link("PageRef", "entry.page", townPage),
          "book": _link("UsedRef", "use.book", book),
          "values": namedRecordOf(typeUse("Values"), {
            width.value: filled == null
                ? skir.DataValue.unfilled
                : textValue(filled),
          }),
          "placement": _placed(index + 1),
        }, type: typeUse("Use")),
      authoredRecord(bell, {
        "name": textValue("Bell"),
        "page": _link("PageRef", "entry.page", square),
        "to": _link("ToRef", "bell.to", use(uses.keys.first), inlet: inlet),
        "placement": _placed(0),
      }, type: typeUse("Bell")),
      authoredRecord(chime, {
        "name": textValue("Chime"),
        "page": _link("PageRef", "entry.page", page),
        "to": skir.DataValue.unfilled,
        "placement": _placed(1),
      }, type: typeUse("Bell")),
    ],
    links: [
      _owned("pages", book, page, "book"),
      _owned("pages", town, townPage, "book"),
      _owned("entries", page, width, "page"),
      for (final name in uses.keys) ...[
        _owned("entries", townPage, use(name), "page"),
        _drawn("uses", use(name), "book", book),
      ],
      _owned("pages", town, square, "book"),
      _owned("entries", square, bell, "page"),
      _owned("entries", page, chime, "page"),
      _drawn("leads", inlet, "leadsTo", chime),
      for (final point in [inlet, outlet]) ...[
        _owned("points", book, point, "book"),
        _drawn("point.pages", point, "page", page),
      ],
      _drawn("rings", bell, "to", use(uses.keys.first), inlet: inlet),
    ],
    catalog: catalog,
  ).document;

  skir.AuthoringResource _book(
    skir.ResourceId id,
    String title,
    String reuse,
    Map<String, skir.DataValue> setting,
  ) => authoredRecord(id, {
    "title": textValue(title),
    "reuse": namedRecordOf(typeUse(reuse), setting),
  }, type: typeUse("Book"));

  skir.AuthoringResource _page(
    skir.ResourceId id,
    String name,
    skir.ResourceId book,
    List<skir.ResourceId> entries,
  ) => authoredRecord(id, {
    "name": textValue(name),
    "book": _link("PageBookRef", "page.book", book),
    "elements": typedValue(
      "Elements",
      skir.DataValue.createListValue(
        items: [
          for (final entry in entries)
            skir.ListItem(
              id: skir.ItemId(value: entry.value),
              value: _link("ElementRef", "page.elements", entry),
            ),
        ],
      ),
    ),
  }, type: typeUse("Page"));

  skir.DataValue _placed(int row) =>
      Placement.graph(x: 0, y: row * 3, width: 3, height: 2).toAuthoredValue();

  /// The link by which [owner] holds [member], which says so in [field].
  skir.LinkProjection _owned(
    String relation,
    skir.ResourceId owner,
    skir.ResourceId member,
    String field,
  ) => skir.LinkProjection(
    contract: skir.RelationId(value: relation),
    first: owner,
    second: member,
    firstLocation: relation == "entries"
        ? skir.ValuePath(
            segments: [
              skir.PathSegment.createField(name: "elements"),
              skir.PathSegment.createItem(id: skir.ItemId(value: member.value)),
            ],
          )
        : null,
    secondLocation: editorRootPath.field(field),
    inlet: null,
  );

  skir.LinkProjection _drawn(
    String relation,
    skir.ResourceId from,
    String field,
    skir.ResourceId to, {
    skir.ResourceId? inlet,
  }) => skir.LinkProjection(
    contract: skir.RelationId(value: relation),
    first: from,
    second: to,
    firstLocation: editorRootPath.field(field),
    secondLocation: null,
    inlet: inlet,
  );

  skir.DataValue _link(
    String type,
    String endpoint,
    skir.ResourceId target, {
    skir.ResourceId? inlet,
  }) => typedValue(
    type,
    skir.DataValue.createLink(
      endpoint: skir.EndpointId(value: endpoint),
      target: skir.LinkTarget(resource: target, opposite: null, inlet: inlet),
    ),
  );

  CheckedEditorCatalog _catalog() {
    const text = skir.ScalarKind.text;
    const links = {
      // Each reference with the end it is stored at, the type that stores it,
      // the field it is in and the type it leads to.
      "PointPageRef": ("point.pages", "point.page", "Point", "page", "Page"),
      "UsedRef": ("uses", "use.book", "Use", "book", "Book"),
      "ToRef": ("rings", "bell.to", "Bell", "to", "Bell"),
      "LeadsRef": ("leads", "inlet.leadsTo", "Inlet", "leadsTo", "Entry"),
    };
    // The same for each reference to what owns the resource it is in, with the
    // end the owner has.
    const owners = {
      "PageBookRef": ("pages", "page.book", "Page", "book.pages", "Book"),
      "PageRef": ("entries", "entry.page", "Entry", "page.elements", "Page"),
      "BookRef": ("points", "point.book", "Point", "book.points", "Book"),
    };
    // The Realm says of every type where its place is, inherited or not.
    final placement = editorRootPath.field("placement");
    final surface = skir.PresentationId(namespace: "test", name: "page.graph");
    final item = skir.PresentationId(namespace: "test", name: "definition");
    final names = [
      for (final type in ["Bell", "Use", "Point"])
        typePresentation(
          skir.PresentationId(namespace: "test", name: "$type.name"),
          testTypeId(type),
          [skir.PresentationRole.item],
        ),
    ];
    final inspectors = [
      for (final type in ["Book", "Use"])
        inspectorDescriptor("$type.inspector", testTypeId(type)),
    ];
    skir.TypeField field(String type, String name) =>
        skir.TypeField(definition: testTypeId(type), field: name);
    return CheckedEditorCatalog(
      (authoredCatalog(
              [
                declaredGraphPlacement(),
                declaredRecord("Reuse", open: true),
                declaredRecord("Once", parents: ["Reuse"]),
                declaredRecord(
                  "Reusable",
                  fields: {"filled": "Fills"},
                  parents: ["Reuse"],
                ),
                declaredCollection("Fills", "Fill"),
                declaredRecord(
                  "Fill",
                  fields: {
                    "entry": "FillRef",
                    "required": skir.ScalarKind.boolean,
                  },
                ),
                declaredLink(
                  "FillRef",
                  endpoint: "fill.entry",
                  target: "Definition",
                ),
                declaredRecord(
                  "Book",
                  fields: {"title": text, "reuse": "Reuse"},
                ),
                declaredRecord(
                  "Page",
                  fields: {
                    "name": text,
                    "book": "PageBookRef",
                    "elements": "Elements",
                  },
                ),
                declaredCollection("Elements", "ElementRef"),
                declaredLink(
                  "ElementRef",
                  endpoint: "page.elements",
                  target: "Entry",
                ),
                declaredRecord(
                  "Entry",
                  fields: {
                    "name": text,
                    "page": "PageRef",
                    "placement": graphPlacementTypeRef,
                  },
                  open: true,
                  placementField: placement,
                ),
                declaredRecord(
                  "Definition",
                  fields: {"value": text},
                  parents: ["Entry"],
                  placementField: placement,
                ),
                declaredRecord(
                  "Bell",
                  fields: {"to": "ToRef"},
                  parents: ["Entry"],
                  placementField: placement,
                ),
                declaredRecord("Values", fields: {width.value: text}),
                declaredRecord(
                  "Use",
                  fields: {"book": "UsedRef", "values": "Values"},
                  parents: ["Entry"],
                  placementField: placement,
                ),
                declaredRecord(
                  "Point",
                  fields: {
                    "name": text,
                    "book": "BookRef",
                    "page": "PointPageRef",
                    "placement": graphPlacementTypeRef,
                  },
                  open: true,
                  placementField: placement,
                ),
                declaredRecord(
                  "Inlet",
                  fields: {"leadsTo": "LeadsRef"},
                  parents: ["Point"],
                  placementField: placement,
                ),
                declaredRecord(
                  "Outlet",
                  fields: {
                    "connects": skir.ScalarKind.type,
                    "required": skir.ScalarKind.boolean,
                  },
                  parents: ["Point"],
                  placementField: placement,
                ),
                for (final MapEntry(key: type, value: (_, end, _, _, to))
                    in links.entries)
                  declaredLink(type, endpoint: end, target: to),
                for (final MapEntry(key: type, value: (_, end, _, _, to))
                    in owners.entries)
                  declaredLink(type, endpoint: end, target: to),
              ],
              relations: [
                for (final (relation, end, from, _, to) in links.values)
                  declaredRelation(
                    relation,
                    endpointOf(end, from),
                    endpointOf(
                      "$end.other",
                      to,
                      cardinality: skir.EndpointCardinality.many,
                    ),
                  ),
                for (final (relation, end, member, ownerEnd, owner)
                    in owners.values)
                  declaredRelation(
                    relation,
                    endpointOf(
                      ownerEnd,
                      owner,
                      onDelete: skir.RelationDeletePolicy.cascade,
                    ),
                    endpointOf(
                      end,
                      member,
                      cardinality: skir.EndpointCardinality.many,
                    ),
                    families: [skir.resourceOwnershipFamily],
                  ),
                declaredRelation(
                  "fills",
                  endpointOf(
                    "fill.entry",
                    "Book",
                    cardinality: skir.EndpointCardinality.many,
                  ),
                  endpointOf(
                    "fill.entry.other",
                    "Definition",
                    cardinality: skir.EndpointCardinality.many,
                  ),
                ),
              ],
              endpoints: [
                for (final (_, end, from, name, to) in links.values)
                  endpointBinding(
                    end,
                    resource: from,
                    path: [name],
                    target: to,
                  ),
                for (final MapEntry(value: (_, end, member, _, owner))
                    in owners.entries)
                  endpointBinding(
                    end,
                    resource: member,
                    path: [if (member == "Entry") "page" else "book"],
                    target: owner,
                  ),
                endpointBinding(
                  "page.elements",
                  resource: "Page",
                  path: ["elements", skir.FieldPatternSegment.items],
                  target: "Entry",
                ),
              ],
            ).snapshot.toMutable()
            ..reuse = skir.ReuseTypes(
              setting: field("Book", "reuse"),
              reusable: testTypeId("Reusable"),
              use: field("Use", "book"),
              point: field("Point", "page"),
              inlet: field("Inlet", "leadsTo"),
              outlet: field("Outlet", "connects"),
              used: testTypeId("UsedBook"),
              inUse: "InUse",
              ofUse: "of use",
            )
            ..resourceDisplays = [
              for (final display in compiledSdkControlCatalog.resourceDisplays)
                if (display.target == skir.ResourceMatch.anyResource)
                  (display.toMutable()
                        ..label = inputExpression(
                          configuredValueBindingId,
                          field: "name",
                        ))
                      .toFrozen(),
              skir.ResourceDisplayFormulas(
                target: skir.ResourceMatch.wrapDefinition(testTypeId("Book")),
                label: inputExpression(
                  configuredValueBindingId,
                  field: "title",
                ),
                accent: skir.ExpressionNode.wrapLiteral(skir.DataValue.null_),
                icon: skir.ExpressionNode.wrapLiteral(skir.DataValue.null_),
              ),
            ]
            ..presentations = [
              typePresentation(surface, testTypeId("Page"), [
                skir.PresentationRole.workspace,
              ]),
              typePresentation(item, testTypeId("Definition"), [
                skir.PresentationRole.item,
              ]),
              ...names,
              ...inspectors,
            ]
            ..presentationMaterials = [
              typeMaterial(
                surface,
                testTypeId("Page"),
                skir.PresentationRole.workspace,
                elementsGraphNode("page.graph", typeTemplateOf("ElementRef")),
              ),
              typeMaterial(
                item,
                testTypeId("Definition"),
                skir.PresentationRole.item,
                presentationText(
                  "definition.value",
                  inputExpression(configuredValueBindingId, field: "value"),
                ),
              ),
              for (final shown in names)
                typeMaterial(
                  shown.id,
                  (shown.target as skir.PresentationTarget_namedWrapper)
                      .value
                      .definition,
                  skir.PresentationRole.item,
                  presentationText(
                    "name",
                    inputExpression(configuredValueBindingId, field: "name"),
                  ),
                ),
              for (final inspector in inspectors)
                inspectorMaterial(inspector, [
                  presentationNode(
                    "fields",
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

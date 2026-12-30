import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

import "package:typewriter_testkit/typewriter_testkit.dart";

final compiledEntryPageId = skir.ResourceId(value: "page:entry-nodes");
final compiledEntryBookId = skir.ResourceId(value: "book:entry-nodes");
final compiledEntryDestinationId = skir.ResourceId(value: "page:evening");
final compiledEntryFirstId = skir.ResourceId(value: "entry:greeting");
final compiledEntrySecondId = skir.ResourceId(value: "entry:followup");

/// Uses compiler emitted types and layouts with real reciprocal ownership.
AuthoringDocument compiledEntryNodeDocument({
  bool narrow = false,
  bool graphEditor = false,
}) {
  var catalog = CheckedEditorCatalog(compiledSdkControlCatalog);
  final elementType = compiledSdkElementValue.authoredActualType!;
  final pageType = skir.NamedTypeUse(
    definition: skir.TypeDefinitionId(
      typeId: skir.TypeId.createQualified(
        namespace: "kotlin",
        name: "com.typewritermc.library.Page",
      ),
      revision: 1,
    ),
    arguments: const [],
  );
  final pageSelection = selectionOfUse(pageType);
  if (graphEditor) {
    final selected = catalog.selectPresentation(
      pageSelection,
      skir.PresentationRole.inspector,
    ) as SelectedEditorPresentation;
    final snapshot = catalog.snapshot.toMutable();
    snapshot.presentationMaterials = [
      for (final material in snapshot.presentationMaterials)
        if (material.provider == selected.material.provider &&
            material.role == selected.material.role)
          (material.toFrozen().toMutable()
                ..layout = compiledEntryGraphLayout(
                  catalog
                      .collectionItemType(
                        catalog
                            .fields(pageSelection)
                            .singleWhere(
                              (field) => field.template.key == "elements",
                            )
                            .type,
                      )!
                      .portableTemplate,
                ))
              .toFrozen()
        else
          material,
    ];
    catalog = CheckedEditorCatalog(snapshot.toFrozen());
  }
  final defaults = AuthoringDocument(
    catalog: catalog,
    entries: const {},
    links: const [],
  );
  final elementSelection = selectionOfUse(elementType);
  final bookType = catalog.completeUse(compiledSdkBookRecord.configuration)!;
  final bookSelection = compiledSdkBookRecord.configuration;
  final bookPath = editorRootPath.field("book");
  skir.ValuePath bookMembershipPath(skir.ResourceId id) => skir.ValuePath(
    segments: [
      skir.PathSegment.createField(name: "pages"),
      skir.PathSegment.createItem(id: skir.ItemId(value: id.value)),
    ],
  );
  final bookEndpoint = catalog
      .endpointBindingsAt(
        bookSelection,
        bookMembershipPath(compiledEntryPageId),
      )
      .single
      .template
      .endpoint;
  final pageBookEndpoint = catalog
      .endpointBindingsAt(pageSelection, bookPath)
      .single
      .template
      .endpoint;
  final bookRelation = catalog.snapshot.relations.singleWhere(
    (relation) =>
        relation.first.id == bookEndpoint || relation.second.id == bookEndpoint,
  );
  final elementPagePath = editorRootPath.field("page");
  skir.ValuePath membershipPath(skir.ResourceId id) => skir.ValuePath(
    segments: [
      skir.PathSegment.createField(name: "elements"),
      skir.PathSegment.createItem(id: skir.ItemId(value: id.value)),
    ],
  );
  final pageEndpoint = catalog
      .endpointBindingsAt(pageSelection, membershipPath(compiledEntryFirstId))
      .single
      .template
      .endpoint;
  final elementEndpoint = catalog
      .endpointBindingsAt(elementSelection, elementPagePath)
      .single
      .template
      .endpoint;
  final relation = catalog.snapshot.relations.singleWhere(
    (relation) =>
        relation.first.id == pageEndpoint || relation.second.id == pageEndpoint,
  );
  skir.DataValue typedCollection(
    skir.TypeSelection selection,
    String field,
    List<skir.ListItem> items,
  ) {
    final collectionType = catalog
        .fields(selection)
        .singleWhere((candidate) => candidate.template.key == field)
        .type;
    final payload = skir.DataValue.createListValue(items: items);
    return switch (collectionType) {
      skir.TypeUse_namedWrapper(:final value) => skir.DataValue.createNamed(
        actualType: value,
        payload: payload,
      ),
      _ => payload,
    };
  }

  skir.AuthoringResource resource(
    skir.ResourceId id,
    skir.NamedTypeUse type,
    Map<String, skir.DataValue> fields,
  ) => skir.AuthoringResource(
    id: id,
    content: skir.AuthoringRecord(
      types: const [],
      configuration: selectionOfUse(type),
      fields: [
        for (final field in catalog.fields(selectionOfUse(type)))
          skir.FieldValue(
            name: field.template.key,
            value:
                fields[field.template.key] ?? defaults.defaultValue(field.type),
          ),
      ],
    ),
  );
  final nodes = [compiledEntryFirstId, compiledEntrySecondId];
  return AuthoringDocument(
    confirmedObservation: skir.AuthoringObservationId(
      value: "compiled-entry:saved",
    ),
    catalog: catalog,
    entries: {
      compiledEntryBookId: resource(compiledEntryBookId, bookType, {
        for (final field in compiledSdkBookRecord.fields)
          field.name: field.value,
        "title": skir.DataValue.wrapStringValue("Village quests"),
        "pages": typedCollection(bookSelection, "pages", [
          for (final id in [compiledEntryPageId, compiledEntryDestinationId])
            skir.ListItem(
              id: skir.ItemId(value: id.value),
              value: skir.DataValue.createLink(
                endpoint: bookEndpoint,
                target: skir.LinkTarget(
                  resource: id,
                  opposite: bookPath,
                  inlet: null,
                ),
              ),
            ),
        ]),
      }),
      compiledEntryPageId: resource(compiledEntryPageId, pageType, {
        "name": skir.DataValue.wrapStringValue("Village morning"),
        "book": skir.DataValue.createLink(
          endpoint: pageBookEndpoint,
          target: skir.LinkTarget(
            resource: compiledEntryBookId,
            opposite: bookMembershipPath(compiledEntryPageId),
            inlet: null,
          ),
        ),
        "elements": typedCollection(pageSelection, "elements", [
          for (final id in nodes)
            skir.ListItem(
              id: skir.ItemId(value: id.value),
              value: skir.DataValue.createLink(
                endpoint: pageEndpoint,
                target: skir.LinkTarget(
                  resource: id,
                  opposite: elementPagePath,
                  inlet: null,
                ),
              ),
            ),
        ]),
      }),
      compiledEntryDestinationId: resource(
        compiledEntryDestinationId,
        pageType,
        {
          "name": skir.DataValue.wrapStringValue("Village evening"),
          "book": skir.DataValue.createLink(
            endpoint: pageBookEndpoint,
            target: skir.LinkTarget(
              resource: compiledEntryBookId,
              opposite: bookMembershipPath(compiledEntryDestinationId),
              inlet: null,
            ),
          ),
          "elements": typedCollection(pageSelection, "elements", []),
        },
      ),
      for (final (index, id) in nodes.indexed)
        id: resource(id, elementType, {
          "name": skir.DataValue.wrapStringValue(
            index == 0 ? "Welcome to the village" : "Meet the village guide",
          ),
          "page": skir.DataValue.createLink(
            endpoint: elementEndpoint,
            target: skir.LinkTarget(
              resource: compiledEntryPageId,
              opposite: membershipPath(id),
              inlet: null,
            ),
          ),
          "placement": GraphPlacement(
            x: index * 6,
            y: 0,
            width: narrow ? 1 : 4,
            height: 1,
          ).toAuthoredValue(),
        }),
    },
    links: [
      for (final id in [compiledEntryPageId, compiledEntryDestinationId])
        skir.LinkProjection(
          contract: bookRelation.id,
          first: bookRelation.first.id == bookEndpoint
              ? compiledEntryBookId
              : id,
          second: bookRelation.first.id == bookEndpoint
              ? id
              : compiledEntryBookId,
          firstLocation: bookRelation.first.id == bookEndpoint
              ? bookMembershipPath(id)
              : bookPath,
          secondLocation: bookRelation.first.id == bookEndpoint
              ? bookPath
              : bookMembershipPath(id),
          inlet: null,
        ),
      for (final id in nodes)
        skir.LinkProjection(
          contract: relation.id,
          first: relation.first.id == pageEndpoint ? compiledEntryPageId : id,
          second: relation.first.id == pageEndpoint ? id : compiledEntryPageId,
          firstLocation: relation.first.id == pageEndpoint
              ? membershipPath(id)
              : elementPagePath,
          secondLocation: relation.first.id == pageEndpoint
              ? elementPagePath
              : membershipPath(id),
          inlet: null,
        ),
    ],
  );
}

/// The compiled entry Realm whose Village morning page shows its entries as
/// a graph on its surface, beside the Village evening page in the rail, the
/// way the real page workspace does. Its catalog declares [operations].
AuthoringDocument compiledEntryGraphDocument({
  bool narrow = false,
  List<RealmOperation> operations = const [],
}) {
  final document = compiledEntryNodeDocument(narrow: narrow, graphEditor: true);
  final page = document.resource(compiledEntryPageId)!.configuration;
  final selected = document.catalog.selectPresentation(
    page,
    skir.PresentationRole.inspector,
  ) as SelectedEditorPresentation;
  final snapshot = document.catalog.snapshot.toMutable();
  snapshot
    ..resourceOperations = [
      for (final operation in operations) operation.definition,
    ]
    ..presentationMaterials = [
      ...snapshot.presentationMaterials,
      (selected.material.toMutable()..role = skir.PresentationRole.workspace)
          .toFrozen(),
    ]
    ..presentations = [
      for (final presentation in snapshot.presentations)
        if (presentation.id == selected.material.provider)
          (presentation.toFrozen().toMutable()
                ..roles = [
                  ...presentation.roles,
                  skir.PresentationRole.workspace,
                ])
              .toFrozen()
        else
          presentation,
    ];
  return document.copyWith(catalog: CheckedEditorCatalog(snapshot.toFrozen()));
}

/// A fixture page workspace using the production resources graph and bindings.
/// [element] is the type of one member link of the page elements.
skir.PresentationNode compiledEntryGraphLayout(skir.TypeTemplate element) =>
    elementsGraphNode("entry-fixture.graph", element);

/// Compiled entry documents with other item presentations.
extension CompiledEntryItems on AuthoringDocument {
  /// This document, whose catalog gives its entries a concrete item presentation
  /// reading "Concrete surface".
  AuthoringDocument withConcreteEntryItems() {
    final document = this;
    final selected = document.catalog.selectPresentation(
      document.resource(compiledEntryFirstId)!.configuration,
      skir.PresentationRole.item,
    ) as SelectedEditorPresentation;
    final target = skir.PresentationTarget.createNamed(
      definition: compiledSdkElementValue.authoredActualType!.definition,
      arguments: const [],
    );
    final id = skir.PresentationId(namespace: "test", name: "concrete.graph");
    final material =
        (selected.material.toMutable()
              ..provider = id
              ..target = target
              ..layout = skir.PresentationNode(
                nodeId: "concrete.surface",
                properties: skir.PresentationProperties.defaultInstance,
                header: null,
                element: skir.PresentationElement.wrapText(
                  (skir.TextContent.mutable()
                        ..value = skir.ExpressionNode.wrapLiteral(
                          skir.DataValue.wrapStringValue("Concrete surface"),
                        ))
                      .toFrozen(),
                ),
              ))
            .toFrozen();
    final catalog = CheckedEditorCatalog(
      (document.catalog.snapshot.toMutable()
            ..presentations = [
              ...document.catalog.snapshot.presentations,
              (selected.descriptor.toMutable()
                    ..id = id
                    ..target = target)
                  .toFrozen(),
            ]
            ..presentationMaterials = [
              ...document.catalog.snapshot.presentationMaterials,
              material,
            ])
          .toFrozen(),
    );
    return AuthoringDocument(
      catalog: catalog,
      entries: document.entries,
      links: document.links,
    );
  }
}

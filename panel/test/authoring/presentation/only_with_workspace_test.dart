import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

/// [document] where [owner] shows its members in its [role] only when they have
/// a workspace, which of all types but that of [owner] only [paged] have. With
/// a [layout] it lays them out so.
AuthoringDocument restricted(
  AuthoringDocument document,
  skir.ResourceId owner, {
  required Set<skir.TypeDefinitionId> paged,
  skir.PresentationRole role = skir.PresentationRole.workspace,
  skir.ResourcesLayout? layout,
}) {
  final catalog = document.catalog;
  final selected = catalog.selectPresentation(
    document.resource(owner)!.configuration,
    role,
  ) as SelectedEditorPresentation;
  final material = selected.material;
  final resources = switch (role) {
    skir.PresentationRole.workspace => document.shownOn(owner),
    _ => material.layout.onlyResources,
  }!.toMutable()..onlyWithWorkspace = true;
  if (layout != null) resources.layout = layout;
  final restricting =
      (material.toMutable()
            ..layout = skir.PresentationNode(
              nodeId: "restricted",
              properties: skir.PresentationProperties.defaultInstance,
              header: null,
              element: skir.PresentationElement.wrapResources(
                resources.toFrozen(),
              ),
            ))
          .toFrozen();
  final snapshot = catalog.snapshot;
  bool goes(skir.PresentationId provider, bool workspace) =>
      workspace && provider != material.provider;
  final targets = {
    for (final type in paged)
      skir.PresentationId(namespace: "test", name: "page.${type.hashCode}"):
          skir.NamedTypeTemplate(definition: type, arguments: const []),
  };
  const workspace = skir.PresentationRole.workspace;
  return document.copyWith(
    catalog: CheckedEditorCatalog(
      (snapshot.toMutable()
            ..presentations = [
              for (final it in snapshot.presentations)
                if (!goes(it.id, it.roles.contains(workspace))) it,
              for (final MapEntry(key: id, value: target) in targets.entries)
                skir.PresentationDescriptor(
                  id: id,
                  owner: skir.DeclarationOwner.defaultInstance,
                  target: skir.PresentationTarget.wrapNamed(target),
                  roles: const [workspace],
                  priority: 0,
                  pieces: false,
                ),
            ]
            ..presentationMaterials = [
              for (final it in snapshot.presentationMaterials)
                if (it.provider == material.provider && it.role == role)
                  restricting
                else if (!goes(it.provider, it.role == workspace))
                  it,
              for (final MapEntry(key: id, value: target) in targets.entries)
                skir.PresentationMaterial(
                  inheritableNodes: const [],
                  provider: id,
                  target: skir.PresentationTarget.wrapNamed(target),
                  role: workspace,
                  subject: skir.TypeTemplate.wrapNamed(target),
                  dependencies: skir.PresentationDependencies.defaultInstance,
                  layout: skir.PresentationNode(
                    nodeId: "page",
                    properties: skir.PresentationProperties.defaultInstance,
                    header: null,
                    element: null,
                  ),
                ),
            ])
          .toFrozen(),
    ),
  );
}

void main() {
  skir.ExpressionNode number(double value) =>
      literalExpression(skir.DataValue.wrapFloat(value));
  Finder named(String name) => find.descendant(
    of: find.byType(ResourceSurface),
    matching: find.textContaining(name, findRichText: true),
  );
  Future<PanelDriver> open(
    WidgetTester tester,
    AuthoringDocument document,
    skir.ResourceId resource,
  ) async {
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      realmServing(document),
      window(const Size(1600, 1000)),
    ]);
    await panel.openSurface(resource);
    return panel;
  }

  final ending = scene(
    "Ending",
    tracks: [
      track("Camera", kind: "viewTrack"),
      track("Bell", kind: "soundTrack"),
    ],
  );
  for (final (name, layout) in [
    ("list", skir.ResourcesLayout.list),
    (
      "grid",
      skir.ResourcesLayout.createGrid(
        itemExtent: number(240.0),
        aspectRatio: number(1.0),
        spacing: number(16.0),
      ),
    ),
    (
      "graph",
      skir.ResourcesLayout.createGraph(
        direction: skir.GraphDirection.leftToRight,
        appearance: null,
      ),
    ),
    ("timeline", skir.ResourcesLayout.createTimeline(appearance: null)),
  ]) {
    testWidgets("a $name leaves out what has no page", (tester) async {
      final document = restricted(
        realmDocument(scenes: [ending]),
        ending.sceneId,
        paged: {libraryType("viewTrack")},
        layout: layout,
      );
      final panel = await open(tester, document, ending.sceneId);

      expect(named("Camera"), findsWidgets);
      expect(named("Bell"), findsNothing);
      expect(panel.world.requireRealm.saves, isEmpty);
    });
  }

  testWidgets("the tree of a book leaves out what has no page", (tester) async {
    final atlas = book("Atlas");
    final document = restricted(
      realmDocument(
        books: [atlas],
        pages: [page("Intro", book: atlas, kind: "staticPage")],
        scenes: [scene("Ending", book: atlas)],
        catalog: libraryCatalog(scenesInBooks: true),
      ),
      atlas.bookId,
      role: skir.PresentationRole.navigator,
      paged: {libraryType("scene")},
    );
    await open(tester, document, atlas.bookId);
    Finder line(String name) => find.descendant(
      of: find.byType(AuthoredResourceNavigator),
      matching: find.textContaining(name, findRichText: true),
    );

    expect(line("Ending"), findsWidgets);
    expect(line("Intro"), findsNothing);
  });

  testWidgets("a canvas draws no line to a card it leaves out", (tester) async {
    final whole = ExampleRealm.document;
    final arrival = ExampleRealm.named
        .firstWhere((it) => it.$1.endsWith(": Arrival at the quay"))
        .$2;
    GraphData shown() => tester.widget<Graph>(find.byType(Graph)).data;
    skir.TypeDefinitionId typeOf(GraphIdentifier id) =>
        whole.resource(skir.ResourceId(value: id.id))!.configuration.definition;
    await open(tester, whole, arrival);
    final all = shown();
    final line = all.edges.first;
    final paged = {typeOf(line.source), typeOf(line.target)};
    final cards = {
      for (final card in all.elements)
        if (paged.contains(typeOf(card.id))) card.id,
    };
    expect(cards.length, lessThan(all.elements.length));

    final document = restricted(whole, arrival, paged: paged);
    await tester.pumpWidget(const SizedBox.shrink());
    await open(tester, document, arrival);

    expect({for (final card in shown().elements) card.id}, cards);
    expect(
      {for (final edge in shown().edges) edge.id},
      {
        for (final edge in all.edges)
          if (cards.contains(edge.source) && cards.contains(edge.target))
            edge.id,
      },
    );
    final sketch = SurfaceSketch.of(document, arrival)! as CanvasSketch;
    expect(sketch.cards, hasLength(cards.length));
  });
}

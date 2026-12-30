import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  group("something created on a graph", () {
    final card = testTypeId("Card");
    final ground = testTypeId("Ground");
    final page = testTypeId("Page");
    final element = testTypeId("Element");
    final catalog = testCheckedCatalog(
      types: [
        declaredGraphPlacement(),
        declaredRecord(carrierTypeRef, open: true),
        declaredRecord(element, open: true),
        for (final (type, parents) in [
          (card, [element]),
          (ground, [element, carrierTypeRef]),
        ])
          declaredRecord(
            type,
            fields: {
              "placement": skir.TypeTemplate.createNamed(
                definition: graphPlacementTypeRef,
                arguments: const [],
              ),
            },
            placementField: editorRootPath.field("placement"),
            parents: parents,
          ),
        declaredRecord(page),
      ],
      relations: [testOwnershipRelation("owns", owner: page, member: element)],
    );
    final home = skir.ResourceId(value: "page:home");
    final existing = skir.ResourceId(value: "graph:existing");
    final created = skir.ResourceId(value: "graph:created");

    GraphGridRect placed(
      skir.TypeDefinitionId type, {
      required skir.TypeDefinitionId beside,
    }) {
      final draft =
          AuthoringEdit(
            generation: catalog.snapshot.generation,
            catalog: catalog,
            resources: [
              skir.AuthoringResource(
                id: home,
                content: skir.AuthoringRecord(
                  types: const [],
                  configuration: catalog.beginSelection(page),
                  fields: const [],
                ),
              ),
              placedResource(
                existing,
                configuration: catalog.beginSelection(beside),
                placement: GraphPlacement(
                  x: 0,
                  y: 0,
                  width: 9,
                  height: 6,
                ).toAuthoredValue(),
              ),
              placedResource(
                created,
                configuration: catalog.beginSelection(type),
                placement: GraphPlacement(
                  x: 2,
                  y: 2,
                  width: 3,
                  height: 1,
                ).toAuthoredValue(),
              ),
            ],
            links: [
              for (final id in [existing, created])
                skir.LinkProjection(
                  contract: skir.RelationId(value: "owns"),
                  first: home,
                  second: id,
                  firstLocation: null,
                  secondLocation: null,
                  inlet: null,
                ),
            ],
          )..placeCreatedResource(
            ResourceCreationRequest(
              id: created,
              type: type,
              configuration: catalog.beginSelection(type),
            ),
          );
      return draft.resource(created)!.graphRect(catalog)!;
    }

    final standing = GraphGridRect(x: 0, y: 0, width: 9, height: 6);

    test("stands on what carries others", () {
      expect(
        placed(card, beside: ground),
        GraphGridRect(x: 2, y: 2, width: 3, height: 1),
      );
    });

    test("keeps clear of it when it carries others itself", () {
      expect(
        placed(ground, beside: ground).overlaps(standing, gap: 1),
        isFalse,
      );
      expect(placed(ground, beside: card).overlaps(standing, gap: 1), isFalse);
    });
  });
}

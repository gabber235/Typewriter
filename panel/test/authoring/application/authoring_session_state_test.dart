import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  test("matching catalog and authored snapshot expose one draft", () {
    final generation = skir.CatalogGeneration(value: "catalog:7");
    final resource = skir.ResourceId(value: "book:1");
    final snapshot = skir.AuthoringState(
      window: skir.AdmissionWindow(epoch: "fixture", position: 1),
      absent: const [],
      confirmedObservation: skir.AuthoringObservationId(value: "fixture:saved"),
      generation: generation,
      resources: [
        skir.AuthoringResource(
          id: resource,
          content: skir.AuthoringRecord(
            types: const [],
            configuration: skir.TypeSelection.defaultInstance,
            fields: const [],
          ),
        ),
      ],
      links: const [],
      findings: const [],
    );
    final state = AuthoringSessionState(
      snapshot: snapshot,
      catalog: CheckedEditorCatalog(
        testCatalogSnapshot(generation: generation),
      ),
    );

    expect(state.snapshot, snapshot);
    expect(state.confirmedDocument?.generation, snapshot.generation);
    expect(state.confirmedDocument?.resources.keys, contains(resource));
  });

  test("a catalog from another generation cannot form an authored draft", () {
    final snapshot = skir.AuthoringState(
      window: skir.AdmissionWindow(epoch: "fixture", position: 1),
      absent: const [],
      confirmedObservation: skir.AuthoringObservationId(value: "fixture:saved"),
      generation: skir.CatalogGeneration(value: "catalog:7"),
      resources: const [],
      links: const [],
      findings: const [],
    );
    final state = AuthoringSessionState(
      snapshot: snapshot,
      catalog: CheckedEditorCatalog(
        testCatalogSnapshot(
          generation: skir.CatalogGeneration(value: "catalog:8"),
        ),
      ),
    );

    expect(state.confirmedDocument, isNull);
  });
}

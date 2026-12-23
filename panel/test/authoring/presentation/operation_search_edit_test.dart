import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  testWidgets("edits while a later range is open keep its place, a deleted "
      "highlight goes, and the form still closes after a resize", (
    tester,
  ) async {
    final fixture = AuthoredGraphFixture(candidateSearch: true);
    final panel = await fixture.showSourceItem(tester);
    final realm = fixture.realmDouble;
    final empty = realm.document.entries[fixture.page]!;
    final offered = [
      for (var index = 100; index < 250; index++)
        skir.ResourceId(value: "page:$index"),
    ];
    realm
      ..serve(
        realm.document.copyWith(
          entries: {
            ...realm.document.entries,
            for (final id in offered)
              id: skir.AuthoringResource(
                id: id,
                content: skir.AuthoringRecord(
                  types: const [],
                  configuration: empty.content.configuration,
                  fields: const [],
                ),
              ),
          },
        ),
      )
      ..answerReadCollection = (request) async =>
          skir.ReadCollectionResponse.createRows(
            rows: [
              for (final id
                  in offered.skip(request.range.from).take(request.range.limit))
                skir.CollectionReadRow(
                  key: skir.resourceIdValue(id),
                  resource: null,
                ),
            ],
            total: offered.length,
          );
    await panel.settle();
    await panel.resources.row("Source").operations.choose("Move to");
    await panel.tapOn(
      find.bySemanticsLabel(RegExp("Activate search input")).last,
    );
    await panel.queryBar.type("Pa");
    await panel.settle();

    SearchController<dynamic> controller() => ProviderScope.containerOf(
      tester.element(find.byType(SearchTreeResults)),
      listen: false,
    ).read(searchProvider)!;
    ScrollPosition position() => tester
        .state<ScrollableState>(
          find
              .descendant(
                of: find.byType(SearchTreeResults),
                matching: find.byType(Scrollable),
              )
              .first,
        )
        .position;
    int shown() =>
        controller().snapshot.nodes.walk().whereType<SearchResultNode>().length;
    Set<int> readStarts() => {
      for (final read in realm.collectionReads) read.range.from,
    };
    void keepsItsPlace({required int rows, required String? highlighted}) {
      expect(controller().query, "Pa");
      expect(panel.queryBar.isFocused, isTrue);
      expect(shown(), rows);
      expect(position().pixels, position().maxScrollExtent);
      expect(controller().currentPreview?.id, highlighted);
    }

    // Once to the end of the first range, once to the end of the second.
    for (var jump = 0; jump < 2; jump++) {
      position().jumpTo(position().maxScrollExtent);
      await panel.settle();
    }
    expect(readStarts(), {0, 100});
    await panel.press(LogicalKeyboardKey.arrowUp);
    final last = controller().currentPreview?.id;
    expect(last, endsWith(offered.last.value));
    final opened = controller();
    final offset = position().pixels;

    realm.remoteChange(
      (edit) => edit.set(
        authoredFieldLocation(fixture.target, ["placement"]),
        Placement.graph(x: 9, y: 9, width: 4, height: 1).toAuthoredValue(),
      ),
    );
    await panel.settle();
    keepsItsPlace(rows: 150, highlighted: last);
    expect(position().pixels, offset);

    final gone = offered.removeLast();
    fixture.workspace
        .edit(
          label: "Edit",
          policy: EditorCommitPolicy.applyResource,
          apply: (edit) => edit.delete(gone),
        )
        .requireAccepted();
    await panel.settle();
    keepsItsPlace(rows: 149, highlighted: null);
    expect(controller(), same(opened));

    // The resize rebuilds the form, also while it closes.
    tester.view.physicalSize = tester.view.physicalSize * 0.9;
    addTearDown(tester.view.resetPhysicalSize);
    await panel.settle();
    keepsItsPlace(rows: 149, highlighted: null);
    await panel.tapOn(find.text("Cancel"));
    await panel.settle();
    expect(find.byType(SearchTreeResults), findsNothing);
    expect(tester.takeException(), isNull);
  });
}

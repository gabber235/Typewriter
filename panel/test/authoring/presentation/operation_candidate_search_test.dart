import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  testWidgets("the picker explains why the realm refused the search", (
    tester,
  ) async {
    final fixture = AuthoredGraphFixture(candidateSearch: true);
    final panel = await fixture.showSourceItem(tester);
    fixture.realmDouble.answerReadCollection = (_) async =>
        skir.ReadCollectionResponse.createPermissionDeniedError(
          diagnostics: [
            skir.AuthoringDiagnostic(
              code: "permission_denied",
              message: "Pages are locked for this member",
              resource: null,
              path: null,
            ),
          ],
        );
    await panel.resources.row("Source").operations.choose("Move to");
    await panel.tapOn(
      find.bySemanticsLabel(RegExp("Activate search input")).last,
    );
    expect(
      find.textContaining("Pages are locked for this member"),
      findsWidgets,
    );
  });

  testWidgets("a search refused as old reads again on the refreshed "
      "resources", (tester) async {
    final fixture = AuthoredGraphFixture(candidateSearch: true);
    final panel = await fixture.showSourceItem(tester);
    fixture.realmDouble.answerReadCollection = (request) async =>
        fixture.realmDouble.collectionReads.length == 1
        ? skir.ReadCollectionResponse.createStaleObservationError(
            actual: skir.AuthoringObservationId(value: "graph:newer"),
          )
        : _rows([fixture.destination]);
    await panel.resources.row("Source").operations.choose("Move to");
    await panel.settle();
    expect(fixture.realmDouble.collectionReads, hasLength(2));

    await panel.tapOn(
      find.bySemanticsLabel(RegExp("Activate search input")).last,
    );
    await panel.settle();
    expect(find.text(_label(fixture)), findsWidgets);
  });

  testWidgets(
    "closing the operation form ends a search awaiting its first result",
    (tester) async {
      final fixture = AuthoredGraphFixture(candidateSearch: true);
      final panel = await fixture.showSourceItem(tester);
      final answer = Completer<skir.ReadCollectionResponse>();
      fixture.realmDouble.answerReadCollection = (_) => answer.future;
      await panel.resources.row("Source").operations.choose("Move to");
      expect(fixture.realmDouble.collectionReads, hasLength(1));
      await panel.tapOn(find.text("Cancel"));

      answer.complete(
        skir.ReadCollectionResponse.createStaleObservationError(
          actual: skir.AuthoringObservationId(value: "graph:newer"),
        ),
      );
      await panel.settle();
      expect(fixture.realmDouble.collectionReads, hasLength(1));
    },
  );

  testWidgets(
    "an operation form searches the declared candidates of a resource field",
    (tester) async {
      final fixture = AuthoredGraphFixture(candidateSearch: true);
      final panel = await fixture.showSourceItem(tester);
      fixture.realmDouble.answerReadCollection = (_) async =>
          _rows([fixture.destination]);
      await panel.resources.row("Source").operations.choose("Move to");

      await panel.tapOn(
        find.bySemanticsLabel(RegExp("Activate search input")).last,
      );
      await panel.queryBar.type("Dest");
      await panel.settle();
      final read = fixture.realmDouble.collectionReads.last;
      expect(read.search, "Dest");
      final source =
          (read.source as skir.CollectionReadSource_operationCandidatesWrapper)
              .value;
      expect(source.capability, AuthoredGraphFixture.moveCandidateSearch);
      expect(source.invocation.targets, [fixture.source]);
      expect(find.text(_label(fixture)), findsWidgets);
      // The candidate is chosen with the keyboard, like every drop offer.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      await panel.tapOn(find.text("Submit"));
      expect(panel.shows("Submit"), isFalse);
      expect(
        fixture.preparations.last.input
            ?.authoredField("destination")
            ?.authoredString,
        fixture.destination.value,
      );
      expect(
        fixture.workspace.document.relations.children[fixture.destination],
        contains(fixture.source),
      );
    },
  );

  testWidgets("fields without candidates keep their default controls", (
    tester,
  ) async {
    final fixture = AuthoredGraphFixture();
    final panel = await fixture.showSourceItem(tester);
    await panel.resources.row("Source").operations.choose("Move to");
    // The destination is a plain text field, not a candidate search.
    expect(
      find.bySemanticsLabel(RegExp("Activate search input")),
      findsNothing,
    );
    expect(visibleTextFields(), hasLength(1));
    await panel.tapOn(find.text("Cancel"));
  });
}

skir.ReadCollectionResponse _rows(List<skir.ResourceId> found) =>
    skir.ReadCollectionResponse.createRows(
      rows: [
        for (final id in found)
          skir.CollectionReadRow(key: skir.resourceIdValue(id), resource: null),
      ],
      total: found.length,
    );

/// How the working document names the destination page.
String _label(AuthoredGraphFixture fixture) {
  final document = fixture.workspace.document;
  return document.catalog
      .appearanceOf(document.resource(fixture.destination)!)
      .label;
}

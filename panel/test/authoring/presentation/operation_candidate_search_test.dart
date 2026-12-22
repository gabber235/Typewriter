import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  testWidgets("another search going stale leaves this picker running", (
    tester,
  ) async {
    final fixture = AuthoredGraphFixture(candidateSearch: true);
    final panel = await fixture.showSourceItem(tester);
    fixture.realmDouble.answerWatchSearch = (request) => Stream.fromIterable([
      skir.RealmPresentationSearchUpdate.createStaleObservationError(
        subscriptionId: "another-picker",
        observation: skir.StaleAuthoringObservation(
          actual: skir.AuthoringObservationId(value: "other:saved"),
        ),
      ),
      skir.RealmPresentationSearchUpdate.createSnapshot(
        subscriptionId: request.subscriptionId,
        status: skir.RealmPresentationSearchStatus.ready,
        values: [fixture.option(fixture.destination, "Still available")],
        guidance: const [],
        diagnostics: const [],
      ),
    ]);
    await panel.resources.row("Source").operations.choose("Move to");
    await panel.tapOn(
      find.bySemanticsLabel(RegExp("Activate search input")).last,
    );
    await panel.queryBar.type("Still");
    await panel.settle();
    expect(find.text("Still available"), findsWidgets);
  });

  testWidgets("the picker explains why the realm rejected the search", (
    tester,
  ) async {
    final fixture = AuthoredGraphFixture(candidateSearch: true);
    final panel = await fixture.showSourceItem(tester);
    fixture.realmDouble.answerWatchSearch = (request) => Stream.value(
      skir.RealmPresentationSearchUpdate.createSnapshot(
        subscriptionId: request.subscriptionId,
        status: skir.RealmPresentationSearchStatus.searchFailedError,
        values: const [],
        guidance: const [],
        diagnostics: [
          (skir.Diagnostic.defaultInstance.toMutable()
                ..message = "The search catalog changed")
              .toFrozen(),
        ],
      ),
    );
    await panel.resources.row("Source").operations.choose("Move to");
    await panel.tapOn(
      find.bySemanticsLabel(RegExp("Activate search input")).last,
    );
    expect(find.text("The search catalog changed"), findsWidgets);
  });

  testWidgets(
    "the picker listens through partial results and releases the finished search",
    (tester) async {
      final fixture = AuthoredGraphFixture(candidateSearch: true);
      final panel = await fixture.showSourceItem(tester);
      final updates =
          StreamController<skir.RealmPresentationSearchUpdate>.broadcast();
      addTearDown(updates.close);
      late String subscription;
      fixture.realmDouble.answerWatchSearch = (request) {
        subscription = request.subscriptionId;
        return updates.stream;
      };
      await panel.resources.row("Source").operations.choose("Move to");
      void publish(skir.RealmPresentationSearchStatus status) {
        updates.add(
          skir.RealmPresentationSearchUpdate.createSnapshot(
            subscriptionId: subscription,
            status: status,
            values: [fixture.option(fixture.destination, "Destination page")],
            guidance: const [],
            diagnostics: const [],
          ),
        );
      }

      publish(skir.RealmPresentationSearchStatus.loading);
      await tester.pump();
      expect(updates.hasListener, isTrue);
      publish(skir.RealmPresentationSearchStatus.ready);
      await tester.pump();
      expect(updates.hasListener, isFalse);
      await panel.tapOn(find.text("Cancel"));
    },
  );

  testWidgets(
    "closing the operation form releases a search awaiting its first result",
    (tester) async {
      final fixture = AuthoredGraphFixture(candidateSearch: true);
      final panel = await fixture.showSourceItem(tester);
      final updates =
          StreamController<skir.RealmPresentationSearchUpdate>.broadcast();
      addTearDown(updates.close);
      fixture.realmDouble.answerWatchSearch = (_) => updates.stream;
      await panel.resources.row("Source").operations.choose("Move to");
      expect(updates.hasListener, isTrue);
      await panel.tapOn(find.text("Cancel"));
      expect(updates.hasListener, isFalse);
    },
  );

  testWidgets(
    "an operation form searches the declared candidates of a resource field",
    (tester) async {
      final fixture = AuthoredGraphFixture(candidateSearch: true);
      final requests = <skir.RealmPresentationSearchRequest>[];
      final panel = await fixture.showSourceItem(tester);
      fixture.realmDouble.answerWatchSearch = (request) {
        requests.add(request);
        return Stream.value(
          skir.RealmPresentationSearchUpdate.createSnapshot(
            subscriptionId: request.subscriptionId,
            status: skir.RealmPresentationSearchStatus.ready,
            values: [fixture.option(fixture.destination, "Destination page")],
            guidance: const [],
            diagnostics: const [],
          ),
        );
      };
      await panel.resources.row("Source").operations.choose("Move to");

      await panel.tapOn(
        find.bySemanticsLabel(RegExp("Activate search input")).last,
      );
      await panel.queryBar.type("Dest");
      await panel.settle();
      expect(requests, isNotEmpty);
      expect(
        requests.last.capabilityId,
        AuthoredGraphFixture.moveCandidateSearch,
      );
      expect(requests.last.operationContext, isNotNull);
      expect(requests.last.operationContext!.invocation.targets, [
        fixture.source,
      ]);
      expect(find.text("Destination page"), findsWidgets);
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

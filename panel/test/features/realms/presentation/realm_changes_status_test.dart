import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

/// How long the button collects changes before it shows them.
final _deadline = const CoalesceUpdates<RealmChangesStatus>().duration;

void main() {
  final first = book("First");

  testWidgets("a Realm shows its issues as soon as the Realm opens", (
    tester,
  ) async {
    final panel = await tester.pumpPanel(
      [
        signedIn(ada, organization: acme),
        realm(books: [first]),
      ],
      at: PanelLocation.route(
        OrganizationRoute(organizationId: acme.organizationId.id),
      ),
    );
    panel.world.requireRealm.publication.emit(
      publicationBlockedBy([
        "Missing title",
        "Missing icon",
        "Missing color",
      ], resource: "book:first"),
    );

    await panel.container
        .read(appRouterProvider)
        .navigate(const RealmRouteTree().realm(panel.world.requireRealm.scope));
    await panel.settle();

    expect(_button("3 problems").evaluate().isNotEmpty, isTrue);
  });

  testWidgets("the changes button opens the Realm's issues and Escape closes "
      "them", (tester) async {
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      realm(books: [first]),
    ]);
    await panel.reportPublication(
      publicationBlockedBy(["Missing title"], resource: "book:first"),
    );
    expect(_button("1 problem").evaluate().isNotEmpty, isTrue);

    await tester.tap(_button("1 problem"));
    await panel.settle();
    expect(panel.shows("Missing title"), isTrue);

    await panel.press(LogicalKeyboardKey.escape);
    expect(panel.shows("Missing title"), isFalse);
  });

  testWidgets("a realm that does not answer is told in plain words, and "
      "publishing waits for it", (tester) async {
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      realm(books: [first]),
    ]);
    await panel.reportPublication(readyPublicationStatus());
    await tester.tap(_button("1 change"));
    await panel.settle();
    expect(panel.shows("Publish"), isTrue);

    panel.world.requireRealm.publication.observe(
      const PublicationObservation.unanswered(),
    );
    await panel.eventually(
      () => expect(_button("Checking again…"), findsOneWidget),
    );

    expect(panel.shows("The realm isn’t answering right now"), isTrue);
    expect(panel.shows("We’ll keep trying. You can keep editing."), isTrue);
    expect(panel.shows("Publish"), isFalse);

    panel.world.organizations.stopHost(panel.world.requireRealm.scope.realmId);
    await panel.eventually(
      () => expect(panel.shows("We’ll keep trying."), isTrue),
    );

    await panel.reportPublication(readyPublicationStatus());
    expect(panel.shows("Publish"), isTrue);
  });

  test("projection preserves attention priority across publication states", () {
    RealmChangesState withIssues(int issues) => RealmChangesState(
      publication: const RealmPublicationView.checking(),
      issues: [
        for (var i = 0; i < issues; i++)
          RealmChangesIssue.finding(
            ResourceIssue(
              current: true,
              diagnostic: PortablePresentationDiagnostic(
                code: "issue$i",
                message: "Problem $i",
                severity: skir.DiagnosticSeverity.error,
              ),
            ),
          ),
      ],
    );

    final ready =
        (readyPublicationStatus() as skir.PublicationStatus_readyWrapper).value;
    final variants = <RealmPublicationView, RealmChangesStatus?>{
      RealmPublicationView.empty(
        skir.PublicationStatus_Empty(notices: const []),
      ): const RealmChangesStatus.quiet(),
      RealmPublicationView.current(
        skir.PublicationStatus_Current(
          selected: skir.PublicationId(value: "published"),
          notices: const [],
        ),
      ): const RealmChangesStatus.quiet(),
      RealmPublicationView.ready(
        ready,
        RealmPublishCommand(
          ready.candidate,
          () async => skir.PublishAuthoringResponse.noChanges,
        ),
      ): const RealmChangesStatus.ready(
        0,
      ),
      RealmPublicationView.blocked(
        (blockedPublicationStatus() as skir.PublicationStatus_blockedWrapper)
            .value,
      ): const RealmChangesStatus.stuck(),
      const RealmPublicationView.checking(): null,
      RealmPublicationView.publishing(
        skir.PublicationStatus_Publishing(
          publication: skir.PublicationId(value: "publishing"),
          phase: skir.PublicationActivationPhase.storing,
          releasing: ready.changes,
          next: skir.PublicationPendingReview.defaultInstance,
        ),
      ): const RealmChangesStatus.publishing(),
      const RealmPublicationView.requestActive():
          const RealmChangesStatus.publishing(),
      const RealmPublicationView.unanswered():
          const RealmChangesStatus.unanswered(),
      const RealmPublicationView.unavailable():
          const RealmChangesStatus.stuck(),
      const RealmPublicationView.uncertain("Unknown"):
          const RealmChangesStatus.stuck(),
    };
    for (final entry in variants.entries) {
      final state = RealmChangesState(publication: entry.key);
      expect(state.status, entry.value);
      expect(
        state.copyWith(issues: withIssues(2).issues).status,
        const RealmChangesStatus.problems(2),
      );
    }
    final first = withIssues(2);
    final changedDetails = first.copyWith(
      issues: first.issues.reversed.toList(),
    );
    expect(first.status, changedDetails.status);
  });

  for (final reduced in [false, true]) {
    testWidgets("a burst of changes shows at once at the deadline and keeps "
        "the button usable${reduced ? ", with reduced motion" : ""}", (
      tester,
    ) async {
      final panel = await tester.pumpPanel([
        signedIn(ada, organization: acme),
        realm(books: [first]),
      ], motion: !reduced);
      await panel.reportPublication(
        publicationBlockedBy(["Missing title"], resource: "book:first"),
      );
      final publication = panel.world.requireRealm.publication
        ..emit(
          publicationBlockedBy([
            "Missing title",
            "Missing icon",
          ], resource: "book:first"),
        );
      await tester.pump(_deadline ~/ 3);
      publication.emit(
        publicationBlockedBy([
          "Missing title",
          "Missing icon",
          "Missing color",
        ], resource: "book:first"),
      );
      await tester.pump(_deadline ~/ 3);
      expect(_button("1 problem").evaluate().isNotEmpty, isTrue);
      expect(_button("2 problems").evaluate().isNotEmpty, isFalse);

      await tester.pump(_deadline);
      await panel.settle();
      expect(_button("3 problems").evaluate().isNotEmpty, isTrue);
      expect(_button("1 problem").evaluate().isNotEmpty, isFalse);
      expect(_button("2 problems").evaluate().isNotEmpty, isFalse);

      await tester.tap(_button("3 problems"));
      await panel.settle();
      expect(find.textContaining("Missing color"), findsOneWidget);
    });
  }

  testWidgets("the open card shows new issues before its button does", (
    tester,
  ) async {
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      realm(books: [first]),
    ]);
    await panel.reportPublication(
      publicationBlockedBy(["Missing title"], resource: "book:first"),
    );
    await tester.tap(_button("1 problem"));
    await panel.settle();

    panel.world.requireRealm.publication.emit(
      publicationBlockedBy([
        "Missing title",
        "Missing icon",
      ], resource: "book:first"),
    );
    await tester.pump();
    await tester.pump();

    expect(find.textContaining("Missing title"), findsOneWidget);
    expect(find.textContaining("Missing icon"), findsOneWidget);
    expect(_button("1 problem").evaluate().isNotEmpty, isTrue);

    await tester.pump(_deadline);
    await panel.settle();
    expect(_button("2 problems").evaluate().isNotEmpty, isTrue);
    expect(find.textContaining("Missing icon"), findsOneWidget);
  });

  testWidgets("once everything went out the button says so and leaves", (
    tester,
  ) async {
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      realm(books: [first]),
    ]);
    await panel.reportPublication(readyPublicationStatus());
    expect(panel.shows("1 change"), isTrue);

    // Quicker than the button follows.
    final publication = panel.world.requireRealm.publication
      ..emit(publishingPublicationStatus());
    await tester.pump();
    await tester.pump();
    publication.emit(
      skir.PublicationStatus.createCurrent(
        selected: skir.PublicationId(value: "published"),
        notices: const [],
      ),
    );
    await panel.eventually(() => expect(panel.shows("Published"), isTrue));

    await tester.pump(RealmChangesButton.publishedFor);
    await panel.settle();
    expect(find.byType(StatusButton), findsNothing);
  });
}

/// The button of the Realm's changes reading [text]; a card of the page may
/// say the same.
Finder _button(String text) => find.descendant(
  of: find.byType(WorkspaceActivityButton),
  matching: find.text(text),
);

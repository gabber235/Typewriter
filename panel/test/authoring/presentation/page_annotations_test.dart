import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

skir.ResourceId _named(String name) =>
    ExampleRealm.named.firstWhere((it) => it.$1.endsWith(": $name")).$2;

final _page = _named("Arrival at the quay");
final _area = _named("The sea sets the mood");
final _note = _named("Ask the builders first");
final _scope = AuthoringScope(
  organizationId: acme.organizationId,
  realmId: skir.recordId("realm_instance:main"),
);

/// Notes and areas on a page of the example realm.
void main() {
  Future<PanelDriver> openPage(
    WidgetTester tester, [
    skir.ResourceId? page,
  ]) async {
    final panel = await tester.pumpPanel(
      [signedIn(ada, organization: acme), exampleRealm()],
      at: PanelLocation.route(
        const RealmRouteTree().surface(
          _scope,
          ExampleRealm.document.open(page ?? _page),
        ),
      ),
    );
    await panel.eventually(
      () => find.text("New element").evaluate().isNotEmpty,
    );
    return panel;
  }

  Finder item(skir.ResourceId resource) =>
      find.byKey(Key(AuthoringResourceIdentifier.inScope(_scope, resource).id));
  GraphGridRect placeOf(PanelDriver panel, skir.ResourceId resource) => panel
      .workingDocument
      .resource(resource)!
      .graphRect(panel.workingDocument.catalog)!;
  String textOf(PanelDriver panel) => panel.workingDocument
      .resource(_note)!
      .authoredField("text")!
      .authoredString!;
  Set<skir.ResourceId> elementsOf(PanelDriver panel) =>
      panel.workingDocument.relations.children[_page]!.toSet();
  Finder writing() =>
      find.descendant(of: item(_note), matching: find.byType(EditableText));
  Offset titleOf(WidgetTester tester) =>
      tester.getTopLeft(item(_area)) + const Offset(30, 20);

  testWidgets("an area takes what lies on it along, and undo puts all of it "
      "back at once", (tester) async {
    final panel = await openPage(tester);
    final on = [
      for (final name in ["weather", "calm_sea", "storm_warning"]) _named(name),
    ];
    final beside = placeOf(panel, _named("welcome"));
    final before = {for (final id in on) id: placeOf(panel, id)};

    final gesture = await tester.startGesture(titleOf(tester));
    await tester.pump();
    for (var step = 0; step < 6; step++) {
      await gesture.moveBy(const Offset(0, -25));
      await tester.pump();
    }
    await gesture.up();
    await panel.settle();

    final by = placeOf(panel, on.first).y - before[on.first]!.y;
    expect(by, isNegative);
    for (final id in on) {
      expect(placeOf(panel, id), before[id]!.translate(0, by));
    }
    expect(placeOf(panel, _named("welcome")), beside);

    await panel.pressPrimary(LogicalKeyboardKey.keyZ);
    expect({for (final id in on) id: placeOf(panel, id)}, before);
  });

  testWidgets("an area stays together when somebody else moves it during a "
      "drag", (tester) async {
    final panel = await openPage(tester);
    final all = [
      _area,
      for (final name in ["weather", "calm_sea", "storm_warning"]) _named(name),
    ];
    Set<(int, int)> apart() => {
      for (final id in all)
        (
          placeOf(panel, id).x - placeOf(panel, _area).x,
          placeOf(panel, id).y - placeOf(panel, _area).y,
        ),
    };
    final before = apart();

    final gesture = await tester.startGesture(titleOf(tester));
    await tester.pump();
    await gesture.moveBy(const Offset(0, -60));
    await tester.pump();
    panel.world.requireRealm.remoteChange((edit) {
      for (final id in all) {
        final at = edit.resource(id)!.graphRect(edit.catalog!)!;
        edit.moveGraphPlacement(id, at.x + 3, at.y);
      }
    });
    for (var frame = 0; frame < 10; frame++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await gesture.moveBy(const Offset(0, -60));
    await tester.pump();
    await gesture.up();
    await panel.settle();

    expect(apart(), before);
  });

  testWidgets("an area taken elsewhere brings what lies on it, and a card only "
      "itself", (tester) async {
    final panel = await openPage(tester);
    final on = [
      for (final name in ["weather", "calm_sea", "storm_warning"]) _named(name),
    ];

    expect(panel.workingDocument.withLoad([_area]).toSet(), {_area, ...on});
    expect(panel.workingDocument.withLoad([on.first]), [on.first]);
  });

  testWidgets("deleting an area leaves what lies on it", (tester) async {
    final panel = await openPage(tester);
    final others = elementsOf(panel).difference({_area});

    await tester.tapAt(titleOf(tester));
    await panel.settle();
    await panel.press(LogicalKeyboardKey.delete);
    await panel.dialog.choose("Delete", message: "Delete this?");

    expect(elementsOf(panel), others);
  });

  testWidgets("pulling the corner of an area makes room on it, and leaves what "
      "lies on it where it is", (tester) async {
    final panel = await openPage(tester);
    final before = placeOf(panel, _area);
    final card = placeOf(panel, _named("calm_sea"));

    await tester.tapAt(titleOf(tester));
    await panel.settle();
    final corner = await tester.startGesture(
      tester.getBottomRight(item(_area)) - const Offset(5, 5),
    );
    await tester.pump();
    for (var step = 0; step < 6; step++) {
      await corner.moveBy(const Offset(20, 20));
      await tester.pump();
    }
    await corner.up();
    await panel.settle();

    final after = placeOf(panel, _area);
    expect((after.x, after.y), (before.x, before.y));
    expect(after.width, greaterThan(before.width));
    expect(after.height, greaterThan(before.height));
    expect(placeOf(panel, _named("calm_sea")), card);

    await panel.pressPrimary(LogicalKeyboardKey.keyZ);
    expect(placeOf(panel, _area), before);
  });

  testWidgets("the title of an area stays where it is when a person starts to "
      "write", (tester) async {
    final panel = await openPage(tester);
    await tester.tapAt(titleOf(tester));
    await panel.settle();
    final on = tester.getTopLeft(item(_area));
    final read = tester.getTopLeft(
      find.descendant(
        of: item(_area),
        matching: find.text("The sea sets the mood", findRichText: true),
      ),
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await panel.settle();

    final written = find.descendant(
      of: item(_area),
      matching: find.byType(EditableText),
    );
    expect(
      tester.getTopLeft(written) - tester.getTopLeft(item(_area)),
      within(distance: 0.5, from: read - on),
    );
  });

  testWidgets("a key puts an area around the selected cards", (tester) async {
    final panel = await openPage(tester);
    final before = elementsOf(panel);
    final cards = [_named("steps_ashore"), _named("welcome")];

    await tester.tap(item(cards.first));
    await panel.settle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.tap(item(cards.last));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await panel.settle();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
    await panel.settle();

    final created = elementsOf(panel).difference(before).single;
    expect(
      panel.workingDocument.catalog.carries(
        panel.workingDocument.resource(created)!.configuration,
      ),
      isTrue,
    );
    for (final card in cards) {
      expect(placeOf(panel, created).contains(placeOf(panel, card)), isTrue);
    }

    final title = find.descendant(
      of: item(created),
      matching: find.byType(EditableText),
    );
    await tester.enterText(title, "First steps");
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await panel.settle();
    expect(title, findsNothing);
    expect(find.text("First steps"), findsWidgets);
  });

  testWidgets("a new note is written on at once", (tester) async {
    final panel = await openPage(tester);
    final before = elementsOf(panel);
    await panel.tapOn(find.text("New element"));
    await panel.queryBar.type("note");
    await panel.settle();
    await panel.search.result("Note").tap();
    await panel.settle();

    final created = elementsOf(panel).difference(before).single;
    expect(
      find.descendant(of: item(created), matching: find.byType(EditableText)),
      findsOneWidget,
    );
  });

  for (final (page, offered) in [
    ("Arrival at the quay", true),
    ("The lamp goes out", false),
  ]) {
    testWidgets("$page ${offered ? "offers" : "does not offer"} a note as a "
        "new element", (tester) async {
      final panel = await openPage(tester, _named(page));
      await panel.tapOn(find.text("New element"));
      await panel.queryBar.type("note");
      await panel.settle();

      expect(panel.search.result("Note").isShown, offered);
    });
  }

  group("a note", () {
    testWidgets("shows its formatting while nobody writes", (tester) async {
      await openPage(tester);

      expect(writing(), findsNothing);
      expect(
        find.descendant(
          of: item(_note),
          matching: find.textContaining("**", findRichText: true),
        ),
        findsNothing,
      );
    });

    for (final (way, start) in [
      (
        "pressing it twice",
        (WidgetTester tester) async {
          await tester.tap(item(_note));
          await tester.pump(const Duration(milliseconds: 60));
          await tester.tap(item(_note));
        },
      ),
      (
        "Enter",
        (WidgetTester tester) async {
          await tester.tap(item(_note));
          await tester.pump(const Duration(milliseconds: 400));
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        },
      ),
    ]) {
      testWidgets("is written on after $way, and Escape keeps the words", (
        tester,
      ) async {
        final panel = await openPage(tester);

        await start(tester);
        await panel.settle();
        expect(writing(), findsOneWidget);
        expect(textOf(panel), contains("**both**"));
        await tester.enterText(writing(), "Done, *thanks*");
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await panel.settle();

        expect(writing(), findsNothing);
        expect(textOf(panel), "Done, *thanks*");
        expect(
          SelectableScope.primaryFocusedId(),
          AuthoringResourceIdentifier.inScope(_scope, _note),
          reason: "the keyboard stays on the note",
        );
      });
    }

    testWidgets("is done when a person clicks somewhere else", (tester) async {
      final panel = await openPage(tester);
      await tester.tap(item(_note));
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tap(item(_note));
      await panel.settle();
      await tester.enterText(writing(), "Done");

      await tester.tap(item(_named("welcome")));
      await panel.settle();

      expect(writing(), findsNothing);
      expect(textOf(panel), "Done");
    });
  });
}

import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  final atlas = book("Atlas");
  Page at(String chapter, String name) => Page(
    pageId: skir.ResourceId(value: "page:$name"),
    name: name,
    chapter: chapter,
    bookId: atlas.bookId,
  );
  final start = at("", "Start");
  final story = [
    start,
    at("Act", "Quay"),
    at("Act.Cave", "Echo"),
    at("", "End"),
  ];

  /// Ada has the page Start of the Book open, on the [real] definitions of the
  /// engine when asked.
  Future<PanelDriver> open(
    WidgetTester tester, {
    List<Page>? pages,
    Page? on,
    bool real = false,
  }) async {
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      if (real)
        exampleRealm(
          content: exampleLibrary(books: [atlas], pages: pages ?? story),
        )
      else
        realm(books: [atlas], pages: pages ?? story),
      window(const Size(1600, 1000)),
    ]);
    await panel.openSurface((on ?? start).pageId);
    return panel;
  }

  Finder line(String name) => find.descendant(
    of: find.byType(ResourceTree),
    matching: find.text(name, findRichText: true),
  );
  bool shows(String name) => line(name).evaluate().isNotEmpty;

  /// The tree as the document holds it now, two spaces for each level.
  String tree(PanelDriver panel) {
    final document = panel.working;
    final outline = ResourceOutline.of(
      document,
      OutlineShape.of(document, atlas.bookId)!,
    );
    return [
      for (final item in outline.lines((_) => true))
        "${"  " * item.depth}${item.name}",
    ].join("\n");
  }

  test("the folders on top follow each other and never jump", () {
    final chapters = [for (var level = 1; level <= 8; level++) "Level $level"];
    final atlas = book("Atlas");
    final document = realmDocument(
      books: [atlas],
      pages: [
        for (var depth = 1; depth <= chapters.length; depth++)
          for (final name in ["One", "Two"])
            Page(
              pageId: skir.ResourceId(value: "page:$name$depth"),
              name: name,
              chapter: chapters.take(depth).join("."),
              bookId: atlas.bookId,
            ),
      ],
    );
    final lines = ResourceOutline.of(
      document,
      OutlineShape.of(document, atlas.bookId)!,
    ).lines((_) => true);

    var before = <OutlineFolder, double>{};
    // At least five lines are always in sight.
    for (var step = 1; step <= (lines.length - 5) * 20; step++) {
      final top = step / 20;
      final kept = keptFolders(lines, top);
      for (final (index, (:folder, at: _)) in kept.indexed.skip(1)) {
        expect(folder.parent, kept[index - 1].folder, reason: "at $top");
      }
      // Scrolling a little moves every folder a little, also when it takes its
      // place on top or leaves it.
      final now = {for (final (:folder, :at) in kept) folder: at};
      for (final folder in {...before.keys, ...now.keys}) {
        final own = lines.indexOf(folder) - top;
        expect(
          now[folder] ?? (own > 0 ? own : -1),
          closeTo(before[folder] ?? own, 0.11),
          reason: "${folder.path} at $top",
        );
      }
      before = now;
    }
  });

  testWidgets("a closed chapter stays closed for the next visit", (
    tester,
  ) async {
    final panel = await open(tester);
    expect(shows("Echo"), isTrue);

    await tester.tap(line("Act"));
    await panel.settle();
    expect(shows("Quay"), isFalse);
    expect(shows("Echo"), isFalse);

    await panel.openSurface(atlas.bookId);
    expect(shows("Quay"), isFalse);
  });

  testWidgets("opening a page elsewhere opens the chapters around it", (
    tester,
  ) async {
    final panel = await open(tester);
    await tester.tap(line("Act"));
    await panel.settle();

    await panel.openSurface(story[2].pageId);
    await panel.settle();

    expect(shows("Echo"), isTrue);
  });

  testWidgets("a second click on the open page selects it no more", (
    tester,
  ) async {
    final panel = await open(tester);
    final selection = panel.world.container.read(selectionProvider.notifier);
    await tester.tap(line("Quay"));
    await panel.settle();
    expect(selection.state, hasLength(1));

    await tester.tap(line("Quay"));
    await panel.settle();
    expect(selection.state, isEmpty);
    expect(
      panel.world.container.read(
        routedResourceProvider(panel.world.requireRealm.scope),
      ),
      story[1].pageId,
      reason: "the page stays open",
    );
  });

  testWidgets("the keyboard walks, closes, opens and enters", (tester) async {
    final panel = await open(tester);
    await tester.tap(line("Start"));
    await panel.settle();

    await panel.press(LogicalKeyboardKey.arrowDown);
    await panel.press(LogicalKeyboardKey.arrowLeft);
    expect(shows("Quay"), isFalse);
    await panel.press(LogicalKeyboardKey.keyL);
    await panel.press(LogicalKeyboardKey.keyJ);
    await panel.press(LogicalKeyboardKey.enter);
    await panel.settle();

    expect(
      panel.world.container.read(
        routedResourceProvider(panel.world.requireRealm.scope),
      ),
      story[1].pageId,
    );
  });

  testWidgets("typing leaves only what is called that", (tester) async {
    final panel = await open(tester);
    await tester.tap(line("Start"));
    await panel.press(LogicalKeyboardKey.keyF);
    await tester.enterText(
      find.descendant(
        of: find.byType(ResourceTree),
        matching: find.byType(EditableText),
      ),
      "ech",
    );
    await panel.settle();

    expect(["Act", "Cave", "Echo"].every(shows), isTrue);
    expect(["Start", "Quay", "End"].any(shows), isFalse);
  });

  testWidgets("a page and a chapter get another name where they stand", (
    tester,
  ) async {
    final panel = await open(tester);
    Future<void> rename(String name, String to) async {
      await tester.tap(line(name));
      await panel.settle();
      await panel.press(LogicalKeyboardKey.f2);
      expect(panel.hasFocusOn("Name"), isTrue);
      await tester.enterText(
        find.descendant(
          of: find.byType(ListView),
          matching: find.byType(EditableText),
        ),
        to,
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await panel.settle();
    }

    await rename("Quay", "Harbour");
    await rename("Act", "Prologue");

    expect(tree(panel), """
Start
Prologue
  Harbour
  Cave
    Echo
End""");
  });

  testWidgets("a name written for the game reads like any other", (
    tester,
  ) async {
    final harbour = at("old_town", "harbour_master");
    final panel = await open(tester, pages: [harbour, start], on: harbour);
    expect(shows("Harbour master"), isTrue);
    expect(shows("Old town"), isTrue);
    expect(shows("harbour_master"), isFalse);

    await tester.enterText(
      find.descendant(
        of: find.byType(ResourceTree),
        matching: find.byType(EditableText),
      ),
      "harbour_m",
    );
    await panel.settle();
    expect(shows("Harbour master"), isTrue, reason: "found as it is written");
    await tester.enterText(find.byType(EditableText).first, "");
    await panel.settle();

    await tester.tap(line("Harbour master"));
    await panel.settle();
    await panel.press(LogicalKeyboardKey.f2);
    expect(
      tester
          .widgetList<EditableText>(find.byType(EditableText))
          .map((field) => field.controller.text),
      contains("harbour_master"),
    );
    await panel.press(LogicalKeyboardKey.escape);
  });

  test("a chapter that moves takes its name along as it is written", () {
    final document = realmDocument(
      books: [atlas],
      pages: [at("old_town", "Gate"), at("quay", "Pier")],
    );
    final outline = ResourceOutline.of(
      document,
      OutlineShape.of(document, atlas.bookId)!,
    );
    final change = outline.move([
      outline.byPath["old_town"]!,
    ], const OutlineSpot("quay"));
    expect(change!.folders.values, ["quay.old_town"]);
  });

  testWidgets("erasing letters of a name leaves the page alone", (
    tester,
  ) async {
    final panel = await open(tester, real: true);
    await tester.tap(line("Quay"));
    await panel.settle();
    await panel.press(LogicalKeyboardKey.f2);
    await panel.press(LogicalKeyboardKey.backspace);
    await panel.press(LogicalKeyboardKey.delete);
    await panel.settle();

    expect(tree(panel), contains("Quay"));
    expect(panel.hasFocusOn("Name"), isTrue);
  });

  testWidgets("a copy stands beside its page and gets the keyboard", (
    tester,
  ) async {
    final panel = await open(tester, real: true);
    await tester.tap(line("Quay"));
    await panel.settle();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await panel.press(LogicalKeyboardKey.keyD);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await panel.settle();
    expect("Quay".allMatches(tree(panel)), hasLength(2));

    // The original keeps its name when the copy gets another one.
    final original = panel.working.resource(at("Act", "Quay").pageId);
    await panel.press(LogicalKeyboardKey.f2);
    await tester.enterText(
      find.descendant(
        of: find.byType(ListView),
        matching: find.byType(EditableText),
      ),
      "Pier",
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await panel.settle();
    expect(tree(panel), contains("Pier"));
    expect(panel.working.resource(at("Act", "Quay").pageId), original);
  });

  group("undo on the notice of a deletion", () {
    Future<PanelDriver> deleteQuay(WidgetTester tester) async {
      final panel = await open(tester, real: true);
      await tester.tap(line("Quay"));
      await panel.settle();
      await tester.holdKey(LogicalKeyboardKey.delete, weight: HoldWeight.light);
      await panel.eventually(() => expect(shows("Quay"), isFalse));
      expect(find.text("Deleted Quay"), findsOneWidget);
      return panel;
    }

    testWidgets("brings the page back and keeps what was done after it", (
      tester,
    ) async {
      final panel = await deleteQuay(tester);
      final realm = panel.world.requireRealm;
      final end = story.last.pageId;
      panel.container
          .read(realmEditingProvider(realm.scope))
          .renameResource(end, "Epilogue")
          .requireAccepted();
      await tester.pump();

      await panel.undoOnNotice("Deleted Quay");

      await panel.eventually(() => expect(shows("Quay"), isTrue));
      expect(shows("Epilogue"), isTrue);
      expect(shows("End"), isFalse);
      expect(realm.undone, hasLength(1));
      await panel.settle();
    });

    testWidgets("tells that the Realm did not answer", (tester) async {
      final panel = await deleteQuay(tester);
      await panel.eventually(
        () => expect(
          panel.world.requireRealm.document.resource(story[1].pageId),
          isNull,
        ),
      );
      panel.world.requireRealm.goAway();

      await panel.undoOnNotice("Deleted Quay");

      await panel.eventually(
        () => expect(
          panel.container
              .read(noticesProvider)
              .where((notice) => notice.problem),
          hasLength(1),
        ),
      );
      expect(shows("Quay"), isFalse);
      await panel.settle();
    });
  });

  testWidgets("the menu of a line shows the keys that do the same", (
    tester,
  ) async {
    final panel = await open(tester, real: true);
    await tester.tap(line("Quay"), buttons: kSecondaryButton);
    await panel.settle();

    for (final (name, key) in [
      ("Rename", "F2"),
      ("Duplicate", "D"),
      ("Delete", "Del"),
    ]) {
      final row = tester.getRect(find.text(name).last);
      final keys = find
          .text(key)
          .evaluate()
          .map(
            (cap) =>
                tester.getCenter(find.byElementPredicate((it) => it == cap)),
          );
      expect(
        keys.where((at) => at.dy > row.top && at.dy < row.bottom),
        isNotEmpty,
        reason: name,
      );
    }
  });

  testWidgets("Alt and an arrow move a line among those beside it", (
    tester,
  ) async {
    final panel = await open(tester);
    await tester.tap(line("Start"));
    await panel.settle();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await panel.press(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);

    expect(tree(panel), """
Act
  Quay
  Cave
    Echo
Start
End""");
  });

  testWidgets("a drag lands between two lines or inside a chapter", (
    tester,
  ) async {
    // The real definitions also offer to drop onto a page.
    final panel = await open(tester, real: true);
    Future<void> drag(String name, Offset to) async {
      final gesture = await tester.startGesture(
        tester.getCenter(line(name)),
        kind: PointerDeviceKind.mouse,
      );
      await gesture.moveBy(const Offset(0, 12));
      await tester.pump();
      await gesture.moveTo(to);
      await tester.pump();
      await gesture.moveBy(const Offset(0, 1));
      await tester.pump();
      await gesture.up();
      await panel.settle();
    }

    await drag("End", tester.getCenter(line("Cave")));
    expect(tree(panel), """
Start
Act
  Quay
  Cave
    Echo
    End""");

    await drag("Start", tester.getCenter(line("Quay")) - const Offset(0, 9));
    expect(tree(panel), """
Act
  Start
  Quay
  Cave
    Echo
    End""");
  });

  testWidgets("a book of thousands of pages builds only what shows", (
    tester,
  ) async {
    final pages = [
      for (var index = 0; index < 2000; index++)
        at("Act ${index ~/ 100}", "Scene $index"),
    ];
    final panel = await open(tester, pages: pages, on: pages[1500]);
    await panel.settle();

    expect(shows("Scene 1500"), isTrue);
    expect(shows("Scene 0"), isFalse);
    // Its chapter stays in sight above it.
    expect(shows("Act 15"), isTrue);
    expect(
      find
          .descendant(
            of: find.byType(ResourceTree),
            matching: find.byType(ResourceIcon),
          )
          .evaluate()
          .length,
      lessThan(80),
    );
  });
}

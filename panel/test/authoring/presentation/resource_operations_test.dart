import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  final first = book("First");
  final second = book("Second");
  const reveal = RealmOperation.duplicate();
  const move = RealmOperation.moveTo();
  const delete = RealmOperation.delete();

  testWidgets("menus lead with Open, then list the operations by group", (
    tester,
  ) async {
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      realm(books: [first, second]),
      operations(const [reveal, move, delete]),
    ]);

    final entries = await panel.resources.row("First").operations.open();

    expect(entries, ["Open", "Duplicate", "Move to", "Delete"]);
  });

  testWidgets("the inspector offers the operations declared for it", (
    tester,
  ) async {
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      realm(books: [first, second]),
      operations(const [reveal, move, delete]),
    ]);

    await panel.resources.row("First").select();

    expect(await panel.inspector.openMenu(), ["Open", "Duplicate", "Delete"]);
  });

  final openings = <String, Future<void> Function(PanelDriver panel)>{
    "a double click": (panel) => panel.resources.row("First").open(),
    "the Open menu entry": (panel) =>
        panel.resources.row("First").operations.choose("Open"),
    "the primary keyboard action": (panel) async {
      await panel.resources.row("First").select();
      await panel.pressPrimary(LogicalKeyboardKey.enter);
    },
  };
  for (final MapEntry(key: gesture, value: openWith) in openings.entries) {
    testWidgets("$gesture opens the resource's surface", (tester) async {
      final panel = await tester.pumpPanel([
        signedIn(ada, organization: acme),
        realm(books: [first, second]),
        operations(const [reveal, move, delete]),
      ]);

      await openWith(panel);

      expect(
        panel.path,
        "/organization/acme/realm/main/resource/${first.bookId.value}",
      );
    });
  }

  testWidgets("the Delete key deletes once it was held, without a dialog", (
    tester,
  ) async {
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      realm(books: [first, second]),
      operations(const [reveal, move, delete]),
    ]);

    await panel.resources.row("First").select();
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.watchFor(const Duration(milliseconds: 300));
    expect(find.text("Keep holding to delete First"), findsOneWidget);
    expect(find.text("You can undo this."), findsOneWidget);
    await panel.settle();
    expect(panel.resources.showing("First"), isTrue);

    await tester.holdKey(LogicalKeyboardKey.delete, weight: HoldWeight.light);
    await panel.settle();

    expect(find.byType(AlertDialog), findsNothing);
    expect(panel.resources.showing("First"), isFalse);
    expect(panel.resources.showing("Second"), isTrue);
    await panel.eventually(
      () => expect(
        panel.world.requireRealm.document.resource(first.bookId),
        isNull,
      ),
    );
  });

  testWidgets("a row in the menu deletes several at once, prepared while it "
      "is held", (tester) async {
    var prepared = 0;
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      realm(books: [first, second]),
      operations([
        RealmOperation(
          "Delete",
          group: skir.OperationGroup.destructive,
          consequence: const RealmConsequence.undoable(),
          effect: (run) {
            prepared++;
            run.targets.forEach(run.edit.delete);
          },
        ),
      ]),
    ]);
    await panel.resources.selectOnly([first.bookId, second.bookId]);
    await panel.resources.row("First").contextMenu();
    final at = panel.menu.rectOf("Delete").center;

    final finger = await tester.startGesture(at);
    await tester.pump(const Duration(milliseconds: 160));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text("Hold to delete 2 items"), findsOneWidget);
    expect(prepared, 1);
    await finger.up();
    await panel.settle();
    expect(panel.resources.showing("First"), isTrue);

    await tester.holdAt(at, weight: HoldWeight.light);
    await panel.settle();
    expect(prepared, 1, reason: "the edit was there already");
    expect(panel.resources.showing("First"), isFalse);
    expect(panel.resources.showing("Second"), isFalse);
  });

  testWidgets("what the Realm warns of only once it prepared still asks", (
    tester,
  ) async {
    var warns = false;
    final change = RealmOperation(
      "Publish",
      group: skir.OperationGroup.edit,
      consequenceOf: (_, _) => warns
          ? const RealmConsequence.forGood(outcome: "Everybody sees it.")
          : null,
      effect: (run) => run.targets.forEach(run.edit.delete),
    );
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      realm(books: [first, second]),
      operations([change]),
    ]);
    await panel.resources.row("First").select();
    warns = true;
    await panel.inspector.run("Publish");

    expect(
      find.text("Everybody sees it. This cannot be undone."),
      findsOneWidget,
    );
    expect(panel.resources.showing("First"), isTrue);
  });

  testWidgets("an open menu keeps its resource when the selection changes", (
    tester,
  ) async {
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      realm(books: [first, second]),
      operations(const [reveal, move, delete]),
    ]);

    final menu = await panel.resources.row("First").contextMenu();
    await panel.resources.selectOnly([second.bookId]);
    await menu.choose("Open");

    expect(
      panel.path,
      "/organization/acme/realm/main/resource/${first.bookId.value}",
    );
  });

  testWidgets("a disabled operation shows its reason and does nothing", (
    tester,
  ) async {
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      realm(books: [first, second]),
      operations(const [
        RealmOperation.duplicate(disabledBecause: "The book is unavailable"),
        delete,
      ]),
    ]);
    const entry = "Duplicate (The book is unavailable)";

    final menu = await panel.resources.row("First").contextMenu();
    expect(menu.entries, contains(entry));
    expect(menu.isEnabled(entry), isFalse);
    final before = panel.world.requireRealm.document;
    await menu.choose(entry);

    expect(panel.world.requireRealm.document, same(before));
    expect(
      panel.path,
      isNot("/organization/acme/realm/main/resource/${first.bookId.value}"),
    );
  });

  testWidgets("a screen reader selects a Book in the Library and deletes it", (
    tester,
  ) async {
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      realm(books: [first, second]),
      operations(const [reveal, move, delete]),
    ]);
    await panel.openSurface(libraryId);

    await panel.activateWithScreenReader("First");

    expect(
      semanticsButton("First").getSemanticsData().flagsCollection.isSelected,
      Tristate.isTrue,
    );
    expect(panel.resources.selected, [first.bookId]);
    tester.semantics.tap(
      find.semantics.byLabel(InspectorOperations.moreLabel).first,
    );
    await panel.settle();
    tester.semantics.tap(find.semantics.byLabel("Delete").first);
    await panel.settle();
    expect(panel.resources.showing("First"), isFalse);
    expect(panel.resources.showing("Second"), isTrue);
  });

  testWidgets("a screen reader selects a Tag on the tags graph", (
    tester,
  ) async {
    final legend = tag("Legend");
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      realm(tags: [legend, tag("Myth")]),
    ]);
    await panel.openSurface(taxonomyId);

    await panel.activateWithScreenReader("Legend");

    expect(
      semanticsButton("Legend").getSemanticsData().flagsCollection.isSelected,
      Tristate.isTrue,
    );
    expect(panel.resources.selected, [legend.tagId]);
  });
}

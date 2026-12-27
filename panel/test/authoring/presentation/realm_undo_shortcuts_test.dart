import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  final atlas = book("Atlas");
  final title = authoredFieldLocation(atlas.bookId, ["title"]);

  Future<PanelDriver> openAtlas(
    WidgetTester tester, [
    List<Trait> traits = const [],
  ]) async {
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      realm(books: [atlas]),
      ...traits,
    ]);
    await panel.openSurface(atlas.bookId);
    return panel;
  }

  Matcher holds(String text) =>
      equals(PortablePathValue(skir.DataValue.wrapStringValue(text)));

  testWidgets("a change is undone and done again with buttons and keys", (
    tester,
  ) async {
    final panel = await openAtlas(tester);
    final realm = panel.world.requireRealm;
    (await panel.openEditing())
        .edit(
          label: "Rename",
          apply: (edit) =>
              edit.set(title, skir.DataValue.wrapStringValue("Nova")),
        )
        .requireAccepted();

    await panel.tapOn(find.text("Undo"));
    await panel.eventually(
      () => expect(realm.document.read(title), holds("Atlas")),
    );
    expect(realm.saves, hasLength(1));
    await panel.tapOn(find.text("Redo"));
    await panel.eventually(
      () => expect(realm.document.read(title), holds("Nova")),
    );

    await panel.pressPrimary(LogicalKeyboardKey.keyZ);
    await panel.eventually(
      () => expect(realm.document.read(title), holds("Atlas")),
    );
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await panel.pressPrimary(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await panel.eventually(
      () => expect(realm.document.read(title), holds("Nova")),
    );
  });

  testWidgets("a phone undoes and redoes from the app bar", (tester) async {
    final panel = await openAtlas(tester, [window(const Size(390, 844))]);
    final realm = panel.world.requireRealm;
    (await panel.openEditing())
        .edit(
          label: "Rename",
          apply: (edit) =>
              edit.set(title, skir.DataValue.wrapStringValue("Nova")),
        )
        .requireAccepted();

    for (final (step, text) in [("Undo", "Atlas"), ("Redo", "Nova")]) {
      await panel.tapOn(find.tooltip("Undo or redo"));
      await panel.tapOn(find.text(step));
      await panel.eventually(
        () => expect(realm.document.read(title), holds(text)),
      );
    }
  });

  testWidgets("a text field keeps the undo key for what is typed in it", (
    tester,
  ) async {
    final panel = await openAtlas(tester);
    final realm = panel.world.requireRealm;
    await panel.field("title").type("Nova");
    await panel.eventually(
      () => expect(realm.document.read(title), holds("Nova")),
    );
    expect(panel.field("title").isFocused, isTrue);

    await panel.pressPrimary(LogicalKeyboardKey.keyZ);

    expect(realm.undone, isEmpty);
  });
}

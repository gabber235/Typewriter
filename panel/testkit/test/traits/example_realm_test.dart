import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  test("the example realm holds content of the types it publishes", () {
    final document = ExampleRealm.document;

    expect(document.entries, isNotEmpty);
    for (final entry in document.entries.values) {
      expect(
        document.catalog.completeUse(entry.content.configuration),
        isNotNull,
        reason: "${entry.id.value} has a type the catalog completes",
      );
    }
  });

  test("a new resource starts as the Realm starts its type", () async {
    final double = testWorld([
      signedIn(ada, organization: acme),
      exampleRealm(),
    ]).requireRealm;
    final document = double.document;
    final book = document.entries.values
        .map((entry) => entry.content.configuration)
        .firstWhere(
          (type) =>
              document.catalog.typeDefinitionName(type.definition) == "Book",
        );

    final answer = await double.commands.prepareValue(
      skir.ValuePreparationRequest(
        catalog: document.generation,
        target: skir.PreparationTarget.wrapRecord(book),
        suppliedValue: null,
      ),
    );

    final record = answer.content as skir.PreparedContent_recordWrapper;
    expect(
      {for (final field in record.value.fields) field.name: field.value},
      {
        for (final field in ExampleRealm.starts[book.definition]!)
          field.name: field.value,
      },
    );
  });

  test("the Realm's own Delete is offered on content and not on a section", () {
    final delete = ExampleRealm.operations.firstWhere(
      (operation) => operation.label == "Delete",
    );
    final document = ExampleRealm.document;
    final hidden = [
      for (final id in document.entries.keys)
        if (delete.hiddenOn!(document, id)) id,
    ];

    expect(hidden, isNotEmpty);
    expect(hidden.length, lessThan(document.entries.length));
  });

  testWidgets("the panel creates, deletes and undoes on the real definitions", (
    tester,
  ) async {
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      exampleRealm(),
    ]);
    final double = panel.world.requireRealm;
    final before = double.document.entries.keys.toSet();
    Set<skir.ResourceId> created() =>
        double.document.entries.keys.toSet().difference(before);

    await panel.tapOn(find.text("New Book"));
    await panel.eventually(() => expect(created(), hasLength(1)));
    final book = created().single;

    await panel.resources.selectOnly([book]);
    await panel.press(LogicalKeyboardKey.delete);
    await panel.dialog.choose(
      "Delete",
      message: "Everything inside goes too. Undo brings it back.",
    );
    await panel.eventually(() => expect(created(), isEmpty));

    await panel.tapOn(find.text("Undo"));
    await panel.eventually(() => expect(created(), {book}));
  });
}

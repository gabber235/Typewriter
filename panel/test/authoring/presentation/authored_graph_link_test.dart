import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  final chain = ChainFixture({
    "Smith": const [
      ChainLink("Buy sword", condition: "coins >= 100"),
      ChainLink("Too poor"),
      ChainLink("Buy sword"),
    ],
    "Buy sword": const [],
    "Too poor": const [],
  });
  const conditional = "Link from Smith to Buy sword, 1 of 2, with a condition";
  const second = "Link from Smith to Buy sword, 2 of 2";
  const other = "Link from Smith to Too poor";

  testWidgets("two links between the same entries are told apart in the graph, "
      "and one with a condition says so", (tester) async {
    final panel = await tester.pumpPanel(adaServing(chain.document));
    await panel.openSurface(chain.page);

    for (final link in [conditional, second, other]) {
      expect(panel.shows(link), isTrue, reason: link);
    }
    expect(
      panel.item(conditional).rect.overlaps(panel.item(second).rect),
      isFalse,
    );
  });

  testWidgets("a selected link shows its own condition in the inspector", (
    tester,
  ) async {
    final panel = await tester.pumpPanel(adaServing(chain.document));
    await panel.openSurface(chain.page);

    await panel.item(conditional).select();

    expect(panel.item(conditional).isMarkedSelected, isTrue);
    expect(panel.item(second).isMarkedSelected, isFalse);
    expect(panel.inspector.texts, contains(conditional));
    expect(panel.field("condition formula").value, "coins >= 100");
  });

  testWidgets("deleting a selected link takes out only that link", (
    tester,
  ) async {
    final panel = await tester.pumpPanel(adaServing(chain.document));
    await panel.openSurface(chain.page);

    await panel.item(second).select();
    await panel.inspector.runConfirmed(
      "Delete\nDel",
      question: "Delete 1 item(s)?",
      confirm: "Delete",
    );

    final document = panel.working;
    expect(document.storedLink(chain.linkOf("Smith", 0)), isNotNull);
    expect(document.storedLink(chain.linkOf("Smith", 1)), isNotNull);
    expect(document.storedLink(chain.linkOf("Smith", 2)), isNull);
    expect(chain.itemsOf(document, "Smith"), hasLength(2));
  });

  testWidgets("an entry dropped on the links of another becomes a link that is "
      "always possible", (tester) async {
    final panel = await tester.pumpPanel(adaServing(chain.document));
    await panel.openSurface(chain.page);
    await panel.item("Too poor").select();

    await panel.dragItem("Smith", tester.getRect(find.text("triggers").first));

    await panel.eventually(
      () => expect(chain.itemsOf(panel.working, "Too poor"), hasLength(1)),
    );
    final [link] = chain.itemsOf(panel.working, "Too poor");
    final stored = panel.working.storedLink(chain.linkAt("Too poor", link.id))!;
    expect(stored.target, chain.entry("Smith"));
    expect(stored.conditional, isFalse);
  });

  testWidgets("a link is reached and selected with the keyboard", (
    tester,
  ) async {
    final panel = await tester.pumpPanel(adaServing(chain.document));
    await panel.openSurface(chain.page);
    await panel.item("Smith").select();

    final reached = <String?>{};
    for (var step = 0; step < 6 && !reached.contains(other); step++) {
      await panel.press(LogicalKeyboardKey.tab);
      reached.add(panel.focused);
    }
    expect(reached, contains(other));
    await panel.press(LogicalKeyboardKey.enter);

    expect(panel.item(other).isMarkedSelected, isTrue);
  });
}

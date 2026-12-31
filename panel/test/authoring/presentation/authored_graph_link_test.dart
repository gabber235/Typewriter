import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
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
    expect(panel.field("Condition formula").value, "coins >= 100");
  });

  testWidgets("deleting a selected link takes out only that link", (
    tester,
  ) async {
    final panel = await tester.pumpPanel(adaServing(chain.document));
    await panel.openSurface(chain.page);

    await panel.item(second).select();
    await panel.inspector.holdOperation("Delete");

    final document = panel.working;
    expect(document.storedLink(chain.linkOf("Smith", 0)), isNotNull);
    expect(document.storedLink(chain.linkOf("Smith", 1)), isNotNull);
    expect(document.storedLink(chain.linkOf("Smith", 2)), isNull);
    expect(chain.itemsOf(document, "Smith"), hasLength(2));
  });

  testWidgets("deleting an entry another formula reads first shows the links "
      "that go with it and that formula", (tester) async {
    final chain = ChainFixture({
      "Start": const [ChainLink("Take")],
      "Take": const [ChainLink("Check")],
      "Check": const [
        ChainLink("Pay", condition: "Take.removed", reads: "Take"),
      ],
      "Pay": const [],
    });
    final panel = await tester.pumpPanel([
      ...adaServing(chain.document),
      operations(const [RealmOperation.delete()]),
    ]);
    await panel.openSurface(chain.page);

    await panel.item("Take").select();
    await panel.inspector.holdOperation("Delete");

    const question = "Formulas here use its values and will not work";
    expect(panel.dialog.showing(question), isTrue);
    for (final told in [
      "Link from Start to Take",
      "Link from Take to Check",
      "Link from Check to Pay, with a condition",
    ]) {
      expect(panel.dialog.showing(told), isTrue, reason: told);
    }
    expect(panel.working.resource(chain.entry("Take")), isNotNull);
    await panel.dialog.hold("Delete", message: question);

    expect(panel.working.resource(chain.entry("Take")), isNull);
  });

  testWidgets("holding is enough to delete an entry that no formula reads", (
    tester,
  ) async {
    final panel = await tester.pumpPanel([
      ...adaServing(chain.document),
      operations(const [RealmOperation.delete()]),
    ]);
    await panel.openSurface(chain.page);

    await panel.item("Too poor").select();
    await panel.inspector.holdOperation("Delete");

    expect(panel.working.resource(chain.entry("Too poor")), isNull);
  });

  testWidgets("an entry dropped on the links of another becomes a link that is "
      "always possible", (tester) async {
    final panel = await tester.pumpPanel(adaServing(chain.document));
    await panel.openSurface(chain.page);
    await panel.item("Too poor").select();

    await panel.dragItem("Smith", tester.getRect(find.text("Triggers").first));

    await panel.eventually(
      () => expect(chain.itemsOf(panel.working, "Too poor"), hasLength(1)),
    );
    final [link] = chain.itemsOf(panel.working, "Too poor");
    final stored = panel.working.storedLink(chain.linkAt("Too poor", link.id))!;
    expect(stored.target, chain.entry("Smith"));
    expect(stored.conditional, isFalse);
  });

  final paying = ChainFixture(
    {
      "Kill": const [
        ChainLink("Pay", condition: "coins > 1", values: {"amount": "coins"}),
      ],
      "Shout": const [],
      "Pay": const [],
      "Lost": const [ChainLink("Pay")],
    },
    inputs: {
      "Pay": {"amount": rewardAmountType},
    },
  );
  void expectShoutOnTheLink(PanelDriver panel) {
    final document = panel.working;
    final first = document.storedLink(paying.linkOf("Kill", 0))!;
    expect(first.target, paying.entry("Shout"));
    expect(first.conditional, isTrue);
    final [onward] = paying.itemsOf(document, "Shout");
    final second = document.storedLink(paying.linkAt("Shout", onward.id))!;
    expect(second.target, paying.entry("Pay"));
    expect(second.conditional, isFalse);
    List<skir.ItemId?> filled(skir.ValueLocation link) => [
      for (final input in document.linkInputsAt(document.chainRecordOf(link)!))
        input.item,
    ];
    expect(filled(first.location), isEmpty);
    expect(filled(second.location), [paying.inputId("amount")]);
  }

  testWidgets("an entry dropped on a link goes between: the condition stays on "
      "the first half and the values go to the second", (tester) async {
    final panel = await tester.pumpPanel(adaServing(paying.document));
    await panel.openSurface(paying.page);

    await panel.dragItem(
      "Shout",
      panel.item("Link from Kill to Pay, with a condition").rect,
    );

    await panel.eventually(() => expectShoutOnTheLink(panel));
  });

  testWidgets("an entry is picked for a selected link, and one that already "
      "leads on says why it cannot go there", (tester) async {
    final panel = await tester.pumpPanel(adaServing(paying.document));
    await panel.openSurface(paying.page);
    await panel.item("Link from Kill to Pay, with a condition").select();

    await panel.inspector.run("Put an entry on this link");
    expect(
      panel.search.result("Lost").lines,
      contains("Already goes on to Pay"),
    );
    await panel.search.result("Shout").tap();

    await panel.eventually(() => expectShoutOnTheLink(panel));
  });

  testWidgets("an entry for a link is found by its exact name and by how "
      "people read it", (tester) async {
    final chain = ChainFixture({
      "Kill": const [ChainLink("Pay")],
      "Pay": const [],
      "thanks_for_the_toll": const [],
      "Shout": const [],
    });
    final panel = await tester.pumpPanel(adaServing(chain.document));
    await panel.openSurface(chain.page);
    await panel.item("Link from Kill to Pay").select();
    await panel.inspector.run("Put an entry on this link");

    for (final typed in ["thanks_for", "thanks for"]) {
      await panel.queryBar.type(typed);
      await panel.eventually(
        () => expect(panel.search.result("Shout").isShown, isFalse),
      );
      expect(
        panel.search.result("Thanks for the toll").isShown,
        isTrue,
        reason: typed,
      );
    }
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

  testWidgets("a link is cut in the graph with all it stores", (tester) async {
    final panel = await tester.pumpPanel(adaServing(chain.document));
    await panel.openSurface(chain.page);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(panel.item(other).rect.center);
    await panel.settle();

    await panel.tapOn(find.bySemanticsLabel("Cut this line"));
    await mouse.removePointer();

    final document = panel.working;
    expect(document.storedLink(chain.linkOf("Smith", 1)), isNull);
    expect(chain.itemsOf(document, "Smith"), hasLength(2));
  });

  testWidgets("a line drawn to an entry becomes a link that is always possible "
      "and fills in nothing", (tester) async {
    final panel = await tester.pumpPanel(adaServing(paying.document));
    await panel.openSurface(paying.page);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(panel.item("Shout").rect.center);
    await panel.settle();
    final from = tester.getCenter(
      find
          .byWidgetPredicate(
            (it) =>
                it is Semantics &&
                (it.properties.label ?? "").startsWith("Drag to connect"),
          )
          .first,
    );
    final to = panel.item("Pay").rect.center;

    await mouse.moveTo(from);
    await mouse.down(from);
    for (var step = 1; step <= 8; step++) {
      await mouse.moveTo(Offset.lerp(from, to, step / 8)!);
      await tester.pump();
    }
    await mouse.up();

    await panel.eventually(
      () => expect(paying.itemsOf(panel.working, "Shout"), hasLength(1)),
    );
    final document = panel.working;
    final [link] = paying.itemsOf(document, "Shout");
    final stored = document.storedLink(paying.linkAt("Shout", link.id))!;
    expect(stored.target, paying.entry("Pay"));
    expect(stored.conditional, isFalse);
    expect(
      [
        for (final input in document.linkInputsAt(
          document.chainRecordOf(stored.location)!,
        ))
          input.item,
      ],
      [null],
    );
    await mouse.removePointer();
  });
}

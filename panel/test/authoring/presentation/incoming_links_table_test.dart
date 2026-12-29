import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

/// Three entries that lead to `Pay`, of which only the first two say how much.
final _chain = ChainFixture(
  {
    "Guard": const [
      ChainLink("Pay", values: {"amount": "bounty"}),
    ],
    "Smith": const [
      ChainLink("Pay", values: {"amount": "100"}),
    ],
    "Thief": const [ChainLink("Pay")],
    "Witch": const [ChainLink("Pay")],
    "Pay": const [],
  },
  inputs: {
    "Pay": {"amount": rewardAmountType},
  },
);

void main() {
  /// The formula each link fills in for `amount`, by where the link starts.
  Map<String, String?> amounts(PanelDriver panel) => {
    for (final name in ["Guard", "Smith", "Thief", "Witch"])
      name: switch (panel.working.read(_amountOf(name))) {
        PortablePathValue(:final value) =>
          value
              .authoredField("formula")
              ?.authoredField("source")
              ?.authoredString,
        PortablePathUnavailable() => null,
      },
  };

  testWidgets("an entry shows what every link into it fills in, and a value "
      "changes there for the link it is of", (tester) async {
    final panel = await tester.pumpPanel(adaServing(_chain.document));
    await panel.openSurface(_chain.page);

    await panel.item("Pay").select();
    expect(find.text("Incoming links"), findsOneWidget);
    expect(find.textContaining("2 of 4 links are still open"), findsOneWidget);
    expect(panel.field("amount from Guard formula").value, "bounty");
    expect(find.text("value"), findsNothing);

    await panel.field("Name").focus();
    await panel.tabTo("Fill in amount from Thief", limit: 80);
    await panel.field("amount from Smith formula").type("250");
    await panel.eventually(
      () => expect(amounts(panel), {
        "Guard": "bounty",
        "Smith": "250",
        "Thief": null,
        "Witch": null,
      }),
    );
  });

  testWidgets("an input an entry has because of what runs it has a row for "
      "every link too", (tester) async {
    final greeting = ChainFixture(
      {
        "Smith": const [
          ChainLink("Greet", values: {"protagonist": "100"}),
        ],
        "Thief": const [ChainLink("Greet")],
        "Greet": const [],
      },
      needs: {"protagonist": rewardAmountType},
    );
    final panel = await tester.pumpPanel(adaServing(greeting.document));
    await panel.openSurface(greeting.page);

    await panel.item("Greet").select();

    expect(panel.field("protagonist from Smith formula").value, "100");
    expect(
      find.bySemanticsLabel("Fill in protagonist from Thief"),
      findsOneWidget,
    );
  });

  testWidgets("an entry no link leads to shows no table", (tester) async {
    final panel = await tester.pumpPanel(adaServing(_chain.document));
    await panel.openSurface(_chain.page);

    await panel.item("Guard").select();
    expect(panel.inspector.isOpen, isTrue);
    expect(find.text("Incoming links"), findsNothing);
  });

  testWidgets("filling down gives the links that are still open the same text "
      "as it reads now, in one change", (tester) async {
    final panel = await tester.pumpPanel(adaServing(_chain.document));
    panel.world.requireRealm.answerDisplayFormula = (request) async =>
        skir.DisplayFormulaResponse.createDisplay(
          text: "reward",
          names: const [],
        );
    await panel.openSurface(_chain.page);

    await panel.item("Pay").select();
    await panel.field("Name").focus();
    await panel.activateWithKeyboard(
      find.tooltip("Fill down amount from Guard"),
      limit: 80,
    );
    await panel.eventually(
      () => expect(amounts(panel), {
        "Guard": "bounty",
        "Smith": "100",
        "Thief": "reward",
        "Witch": "reward",
      }),
    );

    await panel.savedAfter();
    expect(find.tooltip("Fill down amount from Guard"), findsNothing);
    expect(find.textContaining("still open"), findsNothing);
  });

  testWidgets("a link that is still open can be filled in with the keyboard, "
      "which goes on in its value", (tester) async {
    final panel = await tester.pumpPanel(adaServing(_chain.document));
    await panel.openSurface(_chain.page);

    await panel.item("Pay").select();
    await panel.field("Name").focus();
    await panel.tabTo("Fill in amount from Thief", limit: 80);
    await panel.press(LogicalKeyboardKey.enter);
    await panel.settle();

    expect(panel.working.read(_amountOf("Thief")), isA<PortablePathValue>());
    expect(
      panel.working.read(_amountOf("Witch")),
      isNot(isA<PortablePathValue>()),
    );
    expect(panel.hasFocusOn("Use a formula for amount from Thief"), isTrue);
  });
}

/// Where the link from the entry named [name] holds its `amount`.
skir.ValueLocation _amountOf(String name) {
  final link = _chain.recordOf(name, 0);
  return skir.ValueLocation(
    resource: link.resource,
    path: skir.ValuePath(
      segments: [
        ...link.path.segments,
        skir.PathSegment.createField(name: "values"),
        skir.PathSegment.createItem(id: _chain.inputId("amount")),
        skir.PathSegment.createField(name: "value"),
      ],
    ),
  );
}

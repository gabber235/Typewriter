import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  final chain = ChainFixture(
    {
      "Smith": const [
        ChainLink("Pay", values: {"amount": "100"}),
      ],
      "Pay": const [],
    },
    inputs: {
      "Pay": {
        "amount": rewardAmountType,
        "note": skir.TypeUse.createNullable(value: rewardAmountType),
      },
    },
  );
  const link = "Link from Smith to Pay";
  List<LinkInput> stored(PanelDriver panel) =>
      panel.working.linkInputsAt(chain.recordOf("Smith", 0));

  testWidgets("a selected link shows what it fills in, and fills in an input "
      "that is still open", (tester) async {
    final panel = await tester.pumpPanel(adaServing(chain.document));
    await panel.openSurface(chain.page);

    await panel.item(link).select();
    expect(panel.field("amount").value, "100");
    await panel.tapOn(find.text("Fill in note"));

    await panel.eventually(
      () => expect(
        [for (final row in stored(panel)) row.item],
        [chain.inputId("amount"), chain.inputId("note")],
      ),
    );
    expect(find.text("Fill in note"), findsNothing);
  });

  testWidgets("what a link fills in can be cleared, which leaves the input "
      "open again", (tester) async {
    final panel = await tester.pumpPanel(adaServing(chain.document));
    await panel.openSurface(chain.page);

    await panel.item(link).select();
    await panel.tapOn(find.byTooltip("Clear amount"));

    expect([for (final row in stored(panel)) row.item], [null, null]);
    expect(find.text("Fill in amount"), findsOneWidget);
  });

  testWidgets("an input an entry has because of what runs it is filled in like "
      "one its creator added", (tester) async {
    final greeting = ChainFixture(
      {
        "Smith": const [ChainLink("Greet")],
        "Greet": const [],
      },
      needs: {"protagonist": rewardAmountType},
    );
    final panel = await tester.pumpPanel(adaServing(greeting.document));
    await panel.openSurface(greeting.page);

    await panel.item("Link from Smith to Greet").select();
    await panel.tapOn(find.text("Fill in protagonist"));

    await panel.eventually(
      () => expect(find.byTooltip("Clear protagonist"), findsOneWidget),
    );
    expect(
      [
        for (final row in panel.working.linkInputsAt(
          greeting.recordOf("Smith", 0),
        ))
          (row.input?.name, row.item),
      ],
      [("protagonist", greeting.inputId("protagonist"))],
    );
  });

  testWidgets("a creator chooses the type of an input from all types", (
    tester,
  ) async {
    final panel = await tester.pumpPanel(adaServing(chain.document));
    await panel.openSurface(chain.page);

    await panel.item("Pay").select();
    await panel.tapOn(find.text("Item 1").first);
    await panel.tapOn(find.text("64 bit float"));
    await TypeChooserDriver(tester).choose("Text");

    expect(
      panel.working.inputsOf(chain.entry("Pay")).first.type,
      skir.TypeUse.wrapScalar(skir.ScalarKind.text),
    );
  });
}

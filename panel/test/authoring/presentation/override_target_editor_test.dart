import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  final faction = OverrideFixture(
    keys: {"name": rewardAmountType, "rank": rewardAmountType},
    fields: ["war_points", "bank"],
  );

  OverrideTarget? stored(PanelDriver panel, OverrideFixture of) =>
      panel.working.overrideTargetOf(of.entry);

  testWidgets("a creator chooses which field of a thing an override changes", (
    tester,
  ) async {
    final panel = await tester.pumpPanel(adaServing(faction.document));
    await panel.openSurface(faction.entry);

    await panel.tapOn(find.text("Choose a field"));
    await panel.tapOn(find.text("bank").last);

    expect(stored(panel, faction)?.field, faction.fieldId("bank"));
  });

  testWidgets("a key without a line is every one, until a line says who", (
    tester,
  ) async {
    final panel = await tester.pumpPanel(adaServing(faction.document));
    await panel.openSurface(faction.entry);
    expect(find.textContaining("every one"), findsNWidgets(2));

    await panel.tapOn(find.text("Fill in name"));

    await panel.eventually(
      () => expect(
        [
          for (final row in stored(panel, faction)!.keys)
            (row.input?.name, row.item),
        ],
        [("name", faction.keyId("name")), ("rank", null)],
      ),
    );
    await panel.tapOn(find.byTooltip("Clear name"));
    expect(find.textContaining("every one"), findsNWidgets(2));
  });

  testWidgets("a variable of a reusable book has the use it is of as a key", (
    tester,
  ) async {
    final gate = OverrideFixture(
      book: "Gate",
      keys: {"name": rewardAmountType},
    );
    final panel = await tester.pumpPanel(adaServing(gate.document));
    await panel.openSurface(gate.entry);
    final type = panel.working.nameOf(gate.bookId);
    expect(find.text("$type, every one"), findsOneWidget);

    await panel.tapOn(find.text("Fill in gate"));

    await panel.eventually(
      () => expect(
        [
          for (final row in stored(panel, gate)!.keys)
            (row.input?.name, row.item != null),
        ],
        [("gate", true), ("name", false)],
      ),
    );
  });

  testWidgets("a variable with one value and no keys leaves nothing to say", (
    tester,
  ) async {
    final gate = OverrideFixture();
    final panel = await tester.pumpPanel(adaServing(gate.document));
    await panel.openSurface(gate.entry);

    expect(find.text("Choose a field"), findsNothing);
    expect(find.text("For"), findsNothing);
  });
}

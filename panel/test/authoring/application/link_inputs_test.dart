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
        ChainLink("Farewell"),
      ],
      "Pay": const [],
      "Farewell": const [],
    },
    inputs: {
      "Pay": {
        "amount": rewardAmountType,
        "note": skir.TypeUse.createNullable(value: rewardAmountType),
      },
    },
  );

  test("a link shows a row for each input of the entry it leads to, also for "
      "one it leaves open", () {
    final rows = chain.document.linkInputsAt(chain.recordOf("Smith", 0));

    expect(
      [for (final row in rows) (row.input?.name, row.input?.needed, row.item)],
      [("amount", true, chain.inputId("amount")), ("note", false, null)],
    );
  });

  test("a link to an entry without inputs shows no rows", () {
    expect(chain.document.linkInputsAt(chain.recordOf("Smith", 1)), isEmpty);
  });

  test("a value whose input is gone stays, so that it can be cleared", () {
    final edit = AuthoringEdit.fromDocument(chain.document)
      ..remove(chain.inputsOf("Pay"), chain.inputId("amount"));
    final rows = edit.toDocument().linkInputsAt(chain.recordOf("Smith", 0));

    expect(
      [for (final row in rows) (row.input?.name, row.item)],
      [("note", null), (null, chain.inputId("amount"))],
    );
  });
}

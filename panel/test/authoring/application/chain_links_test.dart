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
    "Buy sword": const [ChainLink("Smith")],
    "Too poor": const [],
  });

  test("a link has a condition unless that is always met", () {
    final document = chain.document;
    expect(
      [
        for (var index = 0; index < 3; index++)
          document.storedLink(chain.linkOf("Smith", index))!.conditional,
      ],
      [true, false, false],
    );
  });

  test(
    "deleting an entry takes out every link that led to it with all the link "
    "stores",
    () {
      final edit = AuthoringEdit.fromDocument(chain.document)
        ..delete(chain.entry("Buy sword"));
      final document = edit.toDocument();

      final [left] = chain.itemsOf(document, "Smith");
      expect(
        document.storedLink(chain.linkAt("Smith", left.id))?.target,
        chain.entry("Too poor"),
      );
      expect(
        document.links.where((link) => link.contract == chain.relation),
        hasLength(1),
      );
    },
  );

  final reading = ChainFixture({
    "Take": const [ChainLink("Check")],
    "Check": const [
      ChainLink("Take", condition: "Take.removed", reads: "Take"),
      ChainLink("Check", condition: "Check.tries < 3", reads: "Check"),
    ],
  });

  test("an entry is deleted with a link whose condition names that entry", () {
    final edit = AuthoringEdit.fromDocument(reading.document)
      ..delete(reading.entry("Take"));

    final [left] = reading.itemsOf(edit.toDocument(), "Check");
    expect(
      edit.toDocument().storedLink(reading.linkAt("Check", left.id))?.target,
      reading.entry("Check"),
    );
  });

  test("a delete tells the links that go with it and the formulas that stay "
      "without what they read", () {
    final chain = ChainFixture({
      "Start": const [ChainLink("Take")],
      "Take": const [
        ChainLink("Check", condition: "Take.removed", reads: "Take"),
      ],
      "Check": const [
        ChainLink("Pay", condition: "Take.removed", reads: "Take"),
        ChainLink("Take", condition: "Take.removed", reads: "Take"),
      ],
      "Pay": const [],
    });
    final before = chain.document;

    DeletionLosses losses(List<String> deleted) {
      final edit = AuthoringEdit.fromDocument(before);
      for (final entry in deleted) {
        edit.delete(chain.entry(entry));
      }
      return before.lossesIn(edit.toDocument());
    }

    expect(
      losses(["Take"]),
      const DeletionLosses(
        links: [
          "Link from Check to Take, with a condition",
          "Link from Start to Take",
          "Link from Take to Check, with a condition",
        ],
        formulas: ["Link from Check to Pay, with a condition"],
      ),
    );
    expect(
      losses(["Take", "Check"]),
      const DeletionLosses(
        links: [
          "Link from Check to Pay, with a condition",
          "Link from Start to Take",
        ],
        formulas: [],
      ),
    );
    expect(losses(const []).isEmpty, isTrue);
  });

  test("an entry a formula names is no link of that formula", () {
    final document = reading.document;

    expect(
      document.storedLink(reading.linkOf("Check", 0)),
      isA<StoredLink>().having((link) => link.count, "count", 1),
    );
    expect(
      [
        for (final link in document.storedLinksTo(reading.entry("Take")))
          link.location,
      ],
      [reading.linkOf("Check", 0)],
    );
  });
}

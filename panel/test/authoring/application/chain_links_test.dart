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
}

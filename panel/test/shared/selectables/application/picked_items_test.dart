import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";

void main() {
  const order = ["a", "b", "c", "d", "e", "f"];
  const none = PickedItems<String>();

  test("one replaces everything, and stays when it is chosen again", () {
    final picked = none.only("a").only("b");

    expect(picked.items, ["b"]);
    expect(picked.only("b").items, ["b"]);
  });

  group("a range", () {
    test("goes from the anchor to the item, both ways", () {
      final from = none.only("c");

      expect(from.reach("e", order).items, ["c", "d", "e"]);
      expect(from.reach("a", order).items, ["c", "b", "a"]);
    });

    test("grows, shrinks and turns around on the anchor", () {
      final picked = none.only("c").reach("f", order);

      expect(picked.reach("d", order).items, ["c", "d"]);
      expect(picked.reach("c", order).items, ["c"]);
      expect(picked.reach("b", order).items, ["c", "b"]);
    });

    test("starts at the item when nothing is chosen", () {
      final picked = none.reach("b", order);

      expect(picked.items, ["b"]);
      expect(picked.reach("d", order).items, ["b", "c", "d"]);
    });

    test("starts over when the anchor is no longer in the list", () {
      expect(none.only("gone").reach("b", order).items, ["b"]);
    });

    test("keeps what was added one by one, as Finder does", () {
      final picked = none.only("a").toggle("d").reach("f", order);

      expect(picked.items, ["a", "d", "e", "f"]);
      expect(picked.reach("e", order).items, ["a", "d", "e"]);
    });

    test("starts at an item that was just taken out", () {
      final picked = none.only("a").reach("e", order).toggle("c");

      expect(picked.items, ["a", "b", "d", "e"]);
      expect(picked.reach("d", order).items, ["a", "b", "d", "e", "c"]);
    });

    test("comes beside the one before it when that is kept", () {
      final picked = none.only("a").reach("b", order).toggle("d");

      expect(picked.reach("e", order).reach("f", order, keep: true).items, [
        "a",
        "b",
        "d",
        "e",
        "f",
      ]);
      expect(
        none
            .only("c")
            .reach("e", order)
            .reach("a", order, keep: true)
            .items
            .toSet(),
        {"a", "b", "c", "d", "e"},
      );
    });

    test("never holds an item twice", () {
      final picked = none.only("a").toggle("c").toggle("b").reach("d", order);

      expect(picked.items, unorderedEquals(["a", "b", "c", "d"]));
    });
  });

  group("without an order, as on a canvas,", () {
    test("a range is the way that was gone", () {
      final picked = none.only("a").reach("b", []).reach("c", []);

      expect(picked.items, ["a", "b", "c"]);
      expect(picked.reach("b", []).items, ["a", "b"], reason: "going back");
    });
  });

  group("one more", () {
    test("comes or goes, and leaves the others", () {
      final picked = none.only("a").toggle("c");

      expect(picked.items, ["a", "c"]);
      expect(picked.toggle("a").items, ["c"]);
    });
  });

  group("every item", () {
    test("keeps the anchor for the next range", () {
      final picked = none.only("b").all(order);

      expect(picked.items, order);
      expect(picked.reach("c", order).items, ["b", "c"]);
    });

    test("takes the first as the anchor when nothing was chosen", () {
      expect(none.all(order).reach("b", order).items, ["a", "b"]);
    });
  });

  test("a range goes on from what is left when its anchor is gone", () {
    final picked = none.only("a").reach("c", order).without({"a"});

    expect(picked.items, ["b", "c"]);
    expect(picked.reach("d", order).items, ["b", "c", "d"]);
  });
}

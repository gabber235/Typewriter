import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";

void main() {
  const closed = ["Act 1", "Act 2", "Finale"];
  const open = ["Act 1", "Harbour", "Market", "Act 2", "Finale"];

  OutlineMotion motion(
    List<String> before,
    List<String> after, {
    double sight = 10,
    Set<Object> moved = const {},
    OutlineMotion? interrupted,
    double at = 1,
  }) => OutlineMotion(
    before: before,
    after: after,
    topBefore: 0,
    topAfter: 0,
    sight: sight,
    moved: moved,
    interrupted: interrupted,
    at: at,
  );

  test("lines below an opening folder start where they stood", () {
    final opens = motion(closed, open);

    expect(opens.shiftOf("Act 1", 0), 0);
    expect(opens.shiftOf("Act 2", 0), -2);
    expect(opens.shiftOf("Act 2", 0.5), -1);
    expect(opens.shiftOf("Act 2", 1), 0);
  });

  test("a line shows once the lines below made room for it", () {
    final opens = motion(closed, open);

    expect(opens.opacityOf("Harbour", 0), 0);
    expect(opens.opacityOf("Harbour", 0.5), 1);
    expect(opens.opacityOf("Market", 0.5), 0);
    expect(opens.opacityOf("Market", 1), 1);
    expect(opens.opacityOf("Act 2", 0), 1);
  });

  test("lines of a closing folder go in the opposite order", () {
    final closes = motion(open, closed);

    expect(closes.leaving, ["Harbour", "Market"]);
    expect(closes.leavesAt("Harbour", 0.5), 1);
    expect(closes.leavesWith("Harbour", 0.5), 1);
    expect(closes.leavesWith("Market", 0.5), 0);
    expect(closes.shiftOf("Act 2", 0), 2);
  });

  test("a large folder pushes the others out of sight and no further", () {
    final many = ["Act 1", for (var i = 0; i < 500; i++) "Page $i", "Act 2"];
    final opens = motion(["Act 1", "Act 2"], many);

    expect(opens.leaving, ["Act 2"]);
    expect(opens.leavesAt("Act 2", 0), 1);
    expect(opens.leavesAt("Act 2", 1), 12);
    expect(motion(many, ["Act 1", "Act 2"]).shiftOf("Act 2", 0), 11);
  });

  OutlineMotion? between(List<Object> before, List<Object> after) =>
      OutlineMotion.between(
        before: before,
        after: after,
        topBefore: 0,
        topAfter: 0,
        sight: 10,
      );

  test("only the page that a person moved leaves its place", () {
    final moves = between([1, 2, 3, 4, 5, 6], [2, 3, 4, 5, 1, 6])!;

    expect(moves.leaving, [1]);
    expect(moves.shiftOf(3, 0), 1);
    expect(moves.shiftOf(6, 0), 0);
  });

  test("two neighbours slide past each other", () {
    final moves = between([1, 2, 3], [2, 1, 3])!;

    expect(moves.leaving, isEmpty);
    expect(moves.shiftOf(1, 0), -1);
    expect(moves.shiftOf(2, 0), 1);
  });

  test("another name for a folder moves nothing", () {
    expect(between(["Act 1", 1, 2], ["Act one", 1, 2]), isNull);
    expect(between(["Act 1", "Act 2"], ["Act 2", "Act 1"]), isNotNull);
  });

  test("a page that moved comes up in its new place", () {
    final moves = motion(
      ["One", "Two", "Three"],
      ["Two", "Three", "One"],
      moved: {"One"},
    );

    expect(moves.shiftOf("One", 0), 0);
    expect(moves.opacityOf("One", 0), 0);
    expect(moves.leaving, ["One"]);
    expect(moves.leavesAt("One", 0.5), 0);
    expect(moves.shiftOf("Two", 0), 1);
  });

  test("a folder that closes again goes on from where it was", () {
    final opens = motion(closed, open);
    final closes = motion(open, closed, interrupted: opens, at: 0.5);

    // On screen Act 2 stood at 3 - 1 = 2, and its place is 1.
    expect(1 + closes.shiftOf("Act 2", 0), 2);

    final reopens = motion(closed, open, interrupted: closes, at: 0.5);
    expect(reopens.opacityOf("Harbour", 0), closes.leavesWith("Harbour", 0.5));
  });
}

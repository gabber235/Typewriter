import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";

void main() {
  const a = GraphIdentifier("a");
  const b = GraphIdentifier("b");
  const c = GraphIdentifier("c");
  GraphEdge line(GraphIdentifier from, GraphIdentifier to) =>
      GraphEdge(id: "$from $to", source: from, target: to, color: Colors.grey);

  test("going back returns to where a person came from, not to the first line "
      "that leads there", () {
    final walk = GraphWalk();
    final lines = [line(a, c), line(b, c)];
    expect(walk.onward(b, lines), c);
    expect(walk.back(c, lines), b);
  });

  test("going on again from one place takes its next line", () {
    final walk = GraphWalk();
    final lines = [line(a, b), line(a, c)];
    expect(walk.onward(a, lines), b);
    expect(walk.back(b, lines), a);
    expect(walk.onward(a, lines), c);
    expect(walk.back(c, lines), a);
    expect(walk.onward(a, lines), b);
  });

  test("a person who came another way goes back to what leads there", () {
    final walk = GraphWalk();
    final lines = [line(a, b), line(b, c)];
    walk.onward(a, lines);
    expect(walk.back(c, lines), b);
  });
}

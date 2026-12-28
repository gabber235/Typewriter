import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

const _arrows = {
  TraversalDirection.left: LogicalKeyboardKey.arrowLeft,
  TraversalDirection.right: LogicalKeyboardKey.arrowRight,
  TraversalDirection.up: LogicalKeyboardKey.arrowUp,
  TraversalDirection.down: LogicalKeyboardKey.arrowDown,
};

const _letters = {
  TraversalDirection.left: LogicalKeyboardKey.keyH,
  TraversalDirection.right: LogicalKeyboardKey.keyL,
  TraversalDirection.up: LogicalKeyboardKey.keyK,
  TraversalDirection.down: LogicalKeyboardKey.keyJ,
};

/// Something the keyboard can be on, found by its [name].
class _Thing extends StatelessWidget {
  _Thing(
    this.name, {
    this.size = const Size(30, 30),
    this.enabled = true,
    this.autofocus = false,
  }) : super(key: ValueKey(name));

  final String name;
  final Size size;
  final bool enabled;
  final bool autofocus;

  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: enabled,
    autofocus: autofocus,
    child: SizedBox.fromSize(size: size),
  );
}

/// An area found by its [name], with [child] in it.
Widget _area(String name, Widget child, {bool enabled = true}) => FocusArea(
  key: ValueKey(name),
  enabled: enabled,
  child: Padding(padding: const EdgeInsets.all(10), child: child),
);

Widget _row(List<Widget> children) => Row(
  mainAxisSize: MainAxisSize.min,
  crossAxisAlignment: CrossAxisAlignment.start,
  spacing: 12,
  children: children,
);

Widget _column(List<Widget> children) => Column(
  mainAxisSize: MainAxisSize.min,
  crossAxisAlignment: CrossAxisAlignment.start,
  spacing: 12,
  children: children,
);

/// Two buildings under each other, each with two floors, two rooms on a floor
/// and two lamps in a room, all beside each other. "102" is the third-level
/// place in it: second building, first floor, and so on, counted from zero.
Widget _town() => _column([
  _Thing("new", size: const Size(120, 30), autofocus: true),
  for (final building in ["0", "1"])
    _area(
      building,
      _row([
        for (final floor in ["0", "1"])
          _area(
            "$building$floor",
            _row([
              for (final room in ["0", "1"])
                _area(
                  "$building$floor$room",
                  _row([
                    for (final lamp in ["0", "1"])
                      _Thing("$building$floor$room$lamp"),
                  ]),
                ),
            ]),
          ),
      ]),
    ),
]);

/// Every place in [_town].
final _places = [
  "new",
  for (var deep = 1; deep <= 4; deep++)
    for (var at = 0; at < 1 << deep; at++)
      at.toRadixString(2).padLeft(deep, "0"),
];

/// Where a move in [_town] has to end: at the next one beside it, or else at
/// what is beside the thing it is in.
String _expected(String from, TraversalDirection direction) {
  final forward =
      direction == TraversalDirection.right ||
      direction == TraversalDirection.down;
  final vertical =
      direction == TraversalDirection.up ||
      direction == TraversalDirection.down;
  if (from == "new") return direction == TraversalDirection.down ? "0" : from;
  if (vertical) {
    if (forward) return from[0] == "0" ? "1" : from;
    return from[0] == "0" ? "new" : "0";
  }
  // Only the buildings lie under each other.
  for (var deep = from.length; deep > 1; deep--) {
    if (from[deep - 1] == (forward ? "0" : "1")) {
      return "${from.substring(0, deep - 1)}${forward ? "1" : "0"}";
    }
  }
  return from;
}

String? _nameOf(FocusNode? node) {
  final context = node?.context;
  if (context == null) return null;
  if (context.widget.key case ValueKey(:final String value)) return value;
  String? name;
  context.visitAncestorElements((element) {
    if (element.widget.key case ValueKey(:final String value)) name = value;
    return name == null;
  });
  return name;
}

String? get _here => _nameOf(primaryFocus);

extension on PanelDriver {
  Future<void> standOn(String name) async {
    FocusManager.instance.rootScope.descendants
        .firstWhere((node) => node is! FocusScopeNode && _nameOf(node) == name)
        .requestFocus();
    await tester.pump();
    expect(_here, name);
  }

  Future<void> go(LogicalKeyboardKey key, String to) async {
    final from = _here;
    await tester.sendKeyEvent(key);
    await tester.pump();
    expect(_here, to, reason: "${key.keyLabel} from $from");
  }

  Future<void> move(TraversalDirection direction, String to) =>
      go(_arrows[direction]!, to);
}

void main() {
  const left = TraversalDirection.left;
  const right = TraversalDirection.right;
  const up = TraversalDirection.up;
  const down = TraversalDirection.down;
  const enter = LogicalKeyboardKey.enter;
  const escape = LogicalKeyboardKey.escape;
  final mac = TargetPlatformVariant.only(TargetPlatform.macOS);

  for (final (name, keys) in [("arrows", _arrows), ("letters", _letters)]) {
    testWidgets("the $name go from every place to what is beside it", (
      tester,
    ) async {
      final panel = await tester.showComponent(_town());
      for (final from in _places) {
        for (final direction in TraversalDirection.values) {
          await panel.standOn(from);
          await panel.go(keys[direction]!, _expected(from, direction));
        }
      }
    }, variant: mac);
  }

  testWidgets("how a person got somewhere never matters", (tester) async {
    final panel = await tester.showComponent(_town());
    final random = Random(7);
    for (var step = 0; step < 1500; step++) {
      final from = _here!;
      switch (random.nextInt(8)) {
        case 0 when from != "new" && from.length < 4:
          await tester.sendKeyEvent(enter);
          await tester.pump();
          // It goes in by exactly one, whatever was used last.
          expect(_here, startsWith(from));
          expect(_here, hasLength(from.length + 1));
        case 1 when from != "new" && from.length > 1:
          await panel.go(escape, from.substring(0, from.length - 1));
        case final way:
          final direction = TraversalDirection.values[way % 4];
          await panel.move(direction, _expected(from, direction));
      }
    }
  }, variant: mac);

  testWidgets("keys pressed faster than the screen draws count the same", (
    tester,
  ) async {
    final panel = await tester.showComponent(_town());
    await panel.standOn("0000");
    for (final direction in [right, right, right]) {
      await tester.sendKeyEvent(_arrows[direction]!);
    }
    expect(_here, "01");
    await tester.pump();
  }, variant: mac);

  testWidgets("Enter goes back to what was used, one deeper at a time", (
    tester,
  ) async {
    final panel = await tester.showComponent(_town());
    await panel.standOn("0110");
    await panel.move(down, "1");
    await panel.move(up, "0");
    await panel.go(enter, "01");
    await panel.go(enter, "011");
    await panel.go(enter, "0110");
    // Moving onto an area is always the area, never what was used in it.
    await panel.move(left, "010");
    await panel.move(left, "00");
    await panel.go(enter, "000");
  }, variant: mac);

  testWidgets("Tab goes over an area as one, and around inside it", (
    tester,
  ) async {
    final panel = await tester.showComponent(_town());
    const tab = LogicalKeyboardKey.tab;
    await panel.go(tab, "0");
    await panel.go(tab, "1");
    await panel.go(enter, "10");
    await panel.go(tab, "11");
    await panel.go(tab, "10");
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await panel.go(tab, "11");
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  }, variant: mac);

  testWidgets("what changes in an area while the keyboard is elsewhere can "
      "still be reached", (tester) async {
    final node = testFocusNode("field");
    final changes = ValueNotifier(0);
    addTearDown(changes.dispose);
    final panel = await tester.showComponent(
      _row([
        _Thing("before", autofocus: true),
        _area(
          "area",
          ValueListenableBuilder(
            valueListenable: changes,
            builder: (context, change, _) => Focus(
              key: const ValueKey("field"),
              focusNode: node,
              child: SizedBox(width: 30.0 + change, height: 30),
            ),
          ),
        ),
      ]),
    );
    await panel.move(right, "area");
    changes.value++;
    await tester.pump();
    await panel.go(enter, "field");
    await panel.move(left, "before");
    changes.value++;
    await tester.pump();
    await panel.move(right, "area");
    await panel.go(enter, "field");
  }, variant: mac);

  testWidgets("areas and loose buttons of all sizes are beside each other", (
    tester,
  ) async {
    final panel = await tester.showComponent(
      _row([
        _Thing("menu", size: const Size(60, 300), autofocus: true),
        _column([
          _Thing("title", size: const Size(200, 30)),
          _area(
            "only",
            _area("nested", _Thing("one", size: const Size(40, 40))),
          ),
          _area(
            "wrapped",
            SizedBox(
              width: 120,
              child: Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (var tag = 1; tag <= 5; tag++)
                    _Thing("tag $tag", size: Size(tag == 2 ? 20 : 30, 30)),
                ],
              ),
            ),
          ),
        ]),
        _Thing("help", size: const Size(40, 300)),
      ]),
    );
    // tags: 1 2 3 on the first row, 4 5 on the second.
    await panel.standOn("one");
    await panel.move(right, "help");
    await panel.move(left, "wrapped");
    await panel.move(up, "only");
    await panel.go(enter, "nested");
    await panel.move(right, "help");

    await panel.standOn("one");
    await panel.move(up, "title");
    await panel.standOn("one");
    await panel.move(down, "wrapped");
    await panel.move(down, "wrapped");
    await panel.go(enter, "tag 1");
    await panel.move(down, "tag 4");
    await panel.move(right, "tag 5");
    // The row above has one further right.
    await panel.move(right, "tag 3");
    await panel.move(right, "help");
    await panel.standOn("tag 4");
    await panel.move(left, "menu");
    await panel.move(right, "wrapped");
    await panel.standOn("tag 5");
    await panel.move(down, "tag 5");
  }, variant: mac);

  testWidgets("a list moves on inside before it is left", (tester) async {
    Widget list(String name) => _area(
      name,
      SizedBox(
        width: 100,
        height: 120,
        child: ListView.separated(
          itemCount: 40,
          separatorBuilder: (_, _) => const SizedBox(height: 10),
          itemBuilder: (_, index) =>
              _Thing("$name$index", autofocus: index == 0 && name == "a"),
        ),
      ),
    );
    final panel = await tester.showComponent(
      _column([
        _row([list("a"), list("b")]),
        _Thing("save", size: const Size(200, 30)),
      ]),
    );
    for (var next = 1; next < 40; next++) {
      await panel.move(down, "a$next");
      await panel.settle();
      final row = tester.getRect(find.byKey(ValueKey("a$next")));
      final area = tester.getRect(find.byKey(const ValueKey("a")));
      expect(area.expandToInclude(row), area, reason: "a$next is in sight");
    }
    await panel.move(right, "b");
    await panel.move(left, "a");
    await panel.move(down, "save");
    await panel.move(up, "a");
    await panel.go(enter, "a39");
    await panel.move(down, "save");

    await panel.standOn("a39");
    for (var next = 38; next >= 0; next--) {
      await panel.move(up, "a$next");
      await panel.settle();
    }
    await panel.move(up, "a0");
  }, variant: mac);

  testWidgets("a move keeps what it lands on in the middle of its list", (
    tester,
  ) async {
    final nodes = [for (var i = 0; i < 40; i++) FocusNode()];
    addTearDown(() {
      for (final node in nodes) {
        node.dispose();
      }
    });
    final panel = await tester.pumpPanel(
      const [],
      at: PanelLocation.component(
        Center(
          child: SizedBox(
            height: 300,
            width: 300,
            child: FocusArea(
              child: SingleChildScrollView(
                child: Column(
                  children: [
                    for (final node in nodes)
                      Focus(
                        focusNode: node,
                        child: const SizedBox(height: 50, width: 300),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final middle = tester.getCenter(find.byType(SingleChildScrollView)).dy;
    nodes.first.requestFocus();
    await panel.settle();

    // The first ones have nothing above them to show.
    await panel.press(LogicalKeyboardKey.arrowDown);
    expect(nodes[1].rect.center.dy, lessThan(middle));

    for (var i = 0; i < 9; i++) {
      await panel.press(LogicalKeyboardKey.arrowDown);
    }
    expect(nodes[10].hasPrimaryFocus, isTrue);
    expect(nodes[10].rect.center.dy, moreOrLessEquals(middle, epsilon: 1));
  });

  testWidgets("rows scrolled out of sight are never in the way", (
    tester,
  ) async {
    final panel = await tester.showComponent(
      _column([
        _area("area", _Thing("in area")),
        SizedBox(
          width: 100,
          height: 100,
          child: ListView(
            children: [
              for (var row = 0; row < 6; row++)
                _Thing("row $row", size: const Size(100, 40)),
            ],
          ),
        ),
        _Thing("below", autofocus: true),
      ]),
    );
    // Row 3 is built and lies over it, but nobody sees it.
    await panel.standOn("below");
    await panel.move(up, "row 2");
    await panel.move(down, "row 3");
  }, variant: mac);

  testWidgets("what is turned off or gone is passed", (tester) async {
    final off = ValueNotifier(false);
    addTearDown(off.dispose);
    final panel = await tester.showComponent(
      ValueListenableBuilder(
        valueListenable: off,
        builder: (context, off, _) => _row([
          _area(
            "a",
            _row([
              _Thing("a1", autofocus: true),
              _Thing("a2", enabled: !off),
              if (!off) _Thing("a3"),
              _Thing("a4"),
            ]),
          ),
          _area("b", _Thing("b1"), enabled: !off),
          _area("c", _Thing("c1")),
        ]),
      ),
    );
    await panel.move(right, "a2");
    await panel.move(right, "a3");
    await panel.move(left, "a2");
    await panel.standOn("a1");

    off.value = true;
    await tester.pump();
    await panel.move(right, "a4");
    await panel.move(right, "c");
    await panel.move(left, "a");
    await panel.go(enter, "a4");
    await panel.move(left, "a1");

    off.value = false;
    await tester.pump();
    await panel.move(right, "a2");
    await panel.standOn("c");
    await panel.move(left, "b");
  }, variant: mac);

  testWidgets("losing what the keyboard is on leaves it on the area", (
    tester,
  ) async {
    final gone = ValueNotifier(false);
    addTearDown(gone.dispose);
    final panel = await tester.showComponent(
      ValueListenableBuilder(
        valueListenable: gone,
        builder: (context, gone, _) => _row([
          _area(
            "a",
            _row([if (!gone) _Thing("a1", autofocus: true), _Thing("a2")]),
          ),
          _area("b", _Thing("b1")),
        ]),
      ),
    );
    expect(_here, "a1");
    gone.value = true;
    await tester.pump();
    await tester.pump();
    expect(_here, "a");
    await panel.go(enter, "a2");
    await panel.move(right, "b");
  }, variant: mac);
}

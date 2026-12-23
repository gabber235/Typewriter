import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";

void main() {
  test("a row that moves among the shown ones waits until the new order is "
      "asked for", () {
    final list = _LiveList(["a", "b", "c"])
      ..look(["a", "b", "c"])
      ..change(["c", "a", "b"]);
    expect(list.shown, ["a", "b", "c"]);
    expect(list.live.orderWaits, isTrue);

    list.accept();
    expect(list.shown, ["c", "a", "b"]);
    expect(list.live.orderWaits, isFalse);
  });

  test("a result back in its shown order has nothing waiting", () {
    final list = _LiveList(["a", "b", "c"])
      ..look(["a", "b", "c"])
      ..change(["c", "a", "b"])
      ..change(["a", "b", "c"]);

    expect(list.live.orderWaits, isFalse);
  });

  test("a row that leaves goes at once, also while an order waits", () {
    final list = _LiveList(["a", "b", "c", "d"])
      ..look(["a", "b", "c", "d"])
      ..change(["a", "c", "d"]);
    expect(list.shown, ["a", "c", "d"]);
    expect(list.live.orderWaits, isFalse);

    list.change(["d", "a"]);
    expect(list.shown, ["a", "d"]);
    expect(list.live.orderWaits, isTrue);
  });

  test("a row that arrives after all others appears at once, and one that "
      "would push others away waits", () {
    final list = _LiveList(["a", "b"])
      ..look(["a", "b"])
      ..change(["a", "b", "new"]);
    expect(list.shown, ["a", "b", "new"]);
    expect(list.live.orderWaits, isFalse);

    list.change(["a", "between", "b", "new"]);
    expect(list.shown, ["a", "b", "new"]);
    expect(list.live.orderWaits, isTrue);
  });

  test("nobody has to wait for an order before the rows were seen", () {
    final list = _LiveList(_rows(0, 230))
      ..change([..._rows(1, 230), "row 000"]);

    expect(list.shown.first, "row 001");
    expect(list.live.orderWaits, isFalse);
    expect(list.named, isEmpty);
  });

  test("a row that moved far away stays and one that left goes, which is "
      "asked by name", () {
    final list = _LiveList(_rows(0, 230))
      ..look(_rows(0, 10))
      ..change([..._rows(0, 5), ..._rows(6, 230), "row 005"]);
    expect(list.shown, [..._rows(0, 100), "gap of 100"]);
    expect(list.live.orderWaits, isTrue);
    expect(list.named, [
      {"row 005"},
    ]);

    list.change([..._rows(0, 5), ..._rows(6, 230)]);
    expect(list.shown, [..._rows(0, 5), ..._rows(6, 101), "gap of 100"]);
    expect(list.live.orderWaits, isFalse);
  });

  test("a source is asked about no more rows at once than it can name, and "
      "for the rest of a long answer", () {
    final list =
        _LiveList(_rows(0, 230), namesAtOnce: 1, owned: _rows(100, 220).toSet())
          ..look(_rows(0, 10))
          ..change([..._rows(2, 230), "row 000", "row 001"]);

    expect(list.shown.take(100), _rows(0, 100));
    expect(list.named, [
      {"row 000"},
      {"row 000"},
      {"row 001"},
      {"row 001"},
    ]);
  });

  test("scrolling on while an order waits shows no row twice", () {
    final list = _LiveList(_rows(0, 230))
      ..look(_rows(0, 10))
      ..change(["row 150", ..._rows(0, 150), ..._rows(151, 230)]);
    expect(list.shown, [..._rows(0, 100), "gap of 100"]);

    list.look(_rows(80, 90));
    expect(list.shown, [..._rows(0, 150), ..._rows(151, 200), "gap of 30"]);

    list.accept();
    expect(list.shown.take(3), ["row 150", "row 000", "row 001"]);
  });

  test("a kept row is found wherever it moved once the new order is asked "
      "for, without reading the ranges between", () {
    for (final place in [99, 100, 450, 3333, 7998, 7999]) {
      final list = _LiveList(_rows(0, 8000))..look(_rows(0, 10));
      final others = [..._rows(0, 5), ..._rows(6, 8000)];
      list.change([...others.take(place), "row 005", ...others.skip(place)]);
      expect(list.live.orderWaits, isTrue, reason: "moved to $place");
      final before = list.reads;

      list.accept(kept: {"row 005"});

      expect(list.shown, contains("row 005"), reason: "moved to $place");
      expect(list.live.orderWaits, isFalse);
      expect(list.reads - before, lessThanOrEqualTo(14));
    }
  });

  test(
    "a long result shows no more than the next range, and counts the rest",
    () {
      final list = _LiveList(_rows(0, 830))..look(_rows(0, 10));
      expect(list.gap, (count: 100, beyond: 630));

      list.look(_rows(80, 90));
      expect(list.gap, (count: 100, beyond: 530));

      list.change(_rows(0, 250));
      expect(list.gap, (count: 50, beyond: 0));
    },
  );

  test("a kept row that left before the new order was asked for does not hold "
      "it back", () {
    final list = _LiveList(_rows(0, 900))..look(_rows(0, 10));
    list
      ..change([..._rows(0, 5), ..._rows(6, 900), "row 005"])
      ..live = list.live.accepted({"row 005"})
      ..change([..._rows(1, 5), ..._rows(6, 900)]);

    expect(list.shown.take(5), [..._rows(1, 5), "row 006"]);
    expect(list.live.orderWaits, isFalse);
  });

  test("a kept row does not hold back that nothing is found any more", () {
    final list = _LiveList(_rows(0, 900))..look(_rows(0, 10));
    list
      ..change([..._rows(0, 5), ..._rows(6, 900), "row 005"])
      ..live = list.live.accepted({"row 005"})
      ..change([]);

    expect(list.shown, isEmpty);
    expect(list.live.orderWaits, isFalse);
  });

  test("a row that leaves above the part on screen holds nothing back", () {
    final list = _LiveList(_rows(0, 900))..look(_rows(80, 90));
    for (var first = 100; first <= 740; first += 20) {
      list.look(_rows(first, first + 20));
    }

    list.change([..._rows(0, 450), ..._rows(451, 900)]);

    expect(list.live.orderWaits, isFalse);
    expect(list.shown, containsAllInOrder(_rows(701, 800)));
  });

  test("a result that became shorter than where its rows are shown leaves no "
      "gap behind", () {
    final list = _LiveList(_rows(0, 900))..look(_rows(80, 90));
    for (var first = 100; first <= 740; first += 20) {
      list.look(_rows(first, first + 20));
    }

    list.change(["row 750", ..._rows(0, 50), ..._rows(751, 760)]);

    expect(list.live.orderWaits, isTrue);
    expect(list.shown, [..._rows(0, 50), ..._rows(750, 760)]);
  });
}

List<String> _rows(int from, int until) => [
  for (var index = from; index < until; index++)
    "row ${"$index".padLeft(3, "0")}",
];

/// A list over a result in memory, which it reads the way a source does.
final class _LiveList {
  _LiveList(this._result, {int namesAtOnce = 100, this.owned = const {}})
    : live = LiveSearchRanges(
        const SearchRanges(size: 100, gapId: "gap", idOf: _idOf),
        namesAtOnce: namesAtOnce,
      ) {
    _read();
  }

  static String _idOf(String row) => row;

  /// The rows an answer about any named row has as well, as the Realm answers
  /// with what a resource owns.
  final Set<String> owned;

  List<String> _result;
  LiveSearchRanges<String> live;
  SearchDemand? _demand;
  var _wanted = const {0};

  /// How many reads there were.
  int reads = 0;

  /// Asks for the new order while the rows [kept] have the focus or selection.
  void accept({Set<String> kept = const {}}) {
    live = live.accepted(kept);
    _read();
  }

  /// The rows each read asked about by name.
  final named = <Set<String>>[];

  /// The shown rows, with each gap by its size.
  List<String> get shown => [
    for (final node in live.shown.nodes(
      (row) => SearchNode.result(
        result: SearchResult(
          id: row,
          type: const SearchResultType(id: "row", rowRendererId: "row"),
          payload: row,
        ),
      ),
    ))
      switch (node) {
        SearchGapNode(:final count) => "gap of $count",
        SearchResultNode(:final result) => result.id,
        SearchSectionNode(:final id) => id,
      },
  ];

  /// What the only gap stands for, and how much there is beyond it.
  ({int count, int beyond}) get gap {
    final gap = live.shown.nodes((_) => null).whereType<SearchGapNode>().single;
    return (count: gap.count, beyond: gap.beyond);
  }

  void look(List<String> visible) {
    final demand = SearchDemand(visible: visible.toSet());
    _demand = demand;
    _wanted = live.shown.wantedBy(demand)!;
    _read();
  }

  void change(List<String> result) {
    _result = result;
    live = live.restarted(seen: _demand != null);
    _read();
  }

  void _read() {
    while (true) {
      final read = live.nextRead(_wanted);
      if (read == null) break;
      if (++reads > 1000) fail("The list never stops reading");
      final among = read.among;
      if (among != null) named.add(among);
      final offered = [
        for (final row in _result)
          if (among == null || among.contains(row) || owned.contains(row)) row,
      ];
      final rows = offered.skip(read.from).take(100).toList();
      live = live.answered(read, rows, total: offered.length);
    }
    live = live.settled(_wanted, demand: _demand);
  }
}

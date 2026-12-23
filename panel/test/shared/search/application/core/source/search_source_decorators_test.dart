// ignore_for_file: cascade_invocations

import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

/// Every decorator wraps one inner source and owns its lifecycle: the
/// decorated source starts, stops and describes itself through the inner one.
void main() {
  final decorators = <String, SearchSource Function(SearchSource inner)>{
    "cached": (inner) => inner.cached(),
    "debounced": (inner) => inner.debounced(const Duration(milliseconds: 100)),
    "open gated": (inner) => inner.gated((context) => true),
    "limited": (inner) => inner.limited((context) => 10),
    "ranked": (inner) => inner.ranked([
      SearchRankField(text: (result) => result.title, weight: 1),
    ]),
    "distinct": (inner) => inner.distinct(),
    "sectioned": (inner) => inner.inSection(id: "all", title: (_) => "All"),
    "merged": (inner) => [inner].merged(),
    "historical": (inner) => inner.withHistory(
      key: "test",
      label: "Recent",
      capacity: 5,
      storage: MemorySearchHistory(),
      committedSelections: const Stream.empty(),
    ),
  };

  for (final MapEntry(key: name, value: decorate) in decorators.entries) {
    group("a $name source", () {
      test("starts and stops its inner source exactly once", () {
        final inner = FakeSearchSource();
        final source = decorate(inner);

        source.initialize(SearchQueryContext.empty);
        expect(inner.initializeCount, 1);
        source.dispose();

        expect(inner.disposeCount, 1);
      });

      testWidgets("stops a waiting inner search when a gate closes", (
        tester,
      ) async {
        final inner = FakeSearchSource();
        final source = decorate(
          inner.debounced(const Duration(milliseconds: 50)),
        ).gated((context) => context.normalizedQuery.isNotEmpty);
        addTearDown(source.dispose);
        source.initialize(queryContext("initial"));

        source.search(queryContext("alpha"));
        source.search(SearchQueryContext.empty);
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pump(const Duration(milliseconds: 50));

        expect(inner.searches, isEmpty);
      });

      test("offers the selectors of its inner source", () {
        const selectors = [KeyValueSelectorDefinition(id: "tag", key: "#")];
        final source = decorate(FakeSearchSource(selectors: selectors));
        addTearDown(source.dispose);

        expect(source.selectors, selectors);
      });

      test("shows the results its inner source finds", () {
        final inner = FakeSearchSource();
        final source = decorate(inner);
        addTearDown(source.dispose);
        final snapshots = <SearchSourceSnapshot>[];
        final subscription = source.snapshots.listen(snapshots.add);
        addTearDown(subscription.cancel);
        source.initialize(SearchQueryContext.empty);

        inner.emitSnapshot(readySnapshot(nodes: [resultNode("alpha")]));

        expect(resultIds(snapshots.last), ["alpha"]);
      });

      test("passes on gaps, and what a list shows until it is cancelled", () {
        final inner = FakeSearchSource();
        final ranged = _RangedSource(source: inner);
        final source = decorate(ranged);
        addTearDown(source.dispose);
        final snapshots = <SearchSourceSnapshot>[];
        final subscription = source.snapshots.listen(snapshots.add);
        addTearDown(subscription.cancel);
        source.initialize(queryContext("alpha"));
        inner.emitSnapshot(
          readySnapshot(
            nodes: [
              resultNode("alpha"),
              const SearchNode.gap(id: "rest", count: 5),
            ],
          ),
        );
        expect(snapshots.last.nodes.walk().whereType<SearchGapNode>(), [
          const SearchNode.gap(id: "rest", count: 5),
        ]);

        const demand = SearchDemand(visible: {"rest"});
        source.demandRange(demand);
        expect(ranged.demands, [demand]);

        source.cancelSearch();
        source.demandRange(demand);
        expect(ranged.demands, [demand]);
      });
    });
  }

  testWidgets("a debounced source ignores what a list shows of the query it "
      "left", (tester) async {
    final ranged = _RangedSource(source: FakeSearchSource());
    final source = ranged.debounced(const Duration(milliseconds: 100));
    addTearDown(source.dispose);
    source.initialize(SearchQueryContext.empty);

    source.search(queryContext("alpha"));
    source.demandRange(const SearchDemand(visible: {"rest"}));
    expect(ranged.demands, isEmpty);

    await tester.pump(const Duration(milliseconds: 100));
    source.demandRange(const SearchDemand(visible: {"rest"}));
    expect(ranged.demands, hasLength(1));
  });

  test("a merged source leaves out children the query does not reach", () {
    final untagged = _RangedSource(source: FakeSearchSource());
    final tagged = _RangedSource(
      source: FakeSearchSource(selectors: [sourceBackedSelector("tag")]),
    );
    final source = [untagged, tagged].merged();
    addTearDown(source.dispose);
    source.initialize(SearchQueryContext.empty);
    source.search(selectorContext("tag", "Quest"));

    source.demandRange(const SearchDemand(visible: {"rest"}));

    expect(untagged.demands, isEmpty);
    expect(tagged.demands, hasLength(1));
  });

  test("a limited source counts a gap as the results it stands for", () {
    final inner = FakeSearchSource();
    final source = inner.limited((_) => 3);
    addTearDown(source.dispose);
    final snapshots = <SearchSourceSnapshot>[];
    final subscription = source.snapshots.listen(snapshots.add);
    addTearDown(subscription.cancel);
    source.initialize(SearchQueryContext.empty);

    inner.emitSnapshot(
      readySnapshot(
        nodes: [
          resultNode("alpha"),
          const SearchNode.gap(id: "rest", count: 5),
          resultNode("omega"),
        ],
      ),
    );

    expect(snapshots.last.nodes, [
      resultNode("alpha"),
      const SearchNode.gap(id: "rest", count: 2),
    ]);

    inner.emitSnapshot(
      readySnapshot(
        nodes: [const SearchNode.gap(id: "rest", count: 2, beyond: 9)],
      ),
    );

    expect(snapshots.last.nodes, [
      const SearchNode.gap(id: "rest", count: 2, beyond: 1),
    ]);
  });
}

/// Records what a list shows of an inner source.
final class _RangedSource extends DelegatingSearchSource {
  _RangedSource({required super.source});

  final demands = <SearchDemand>[];

  @override
  void demand(SearchDemand demand) => demands.add(demand);

  @override
  void onSnapshot(SearchSourceSnapshot snapshot) => emit(snapshot);
}

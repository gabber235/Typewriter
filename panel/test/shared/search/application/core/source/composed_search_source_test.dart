// ignore_for_file: cascade_invocations

import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  group("ranked", () {
    test("scores each fuzzy match category in priority order", () {
      final scores = [
        scoreFuzzySearchMatch("home", "home"),
        scoreFuzzySearchMatch("home", "homepage"),
        scoreFuzzySearchMatch("home", "large home icon"),
        scoreFuzzySearchMatch("home", "myhomeicon"),
        scoreFuzzySearchMatch("mhi", "my home icon"),
        scoreFuzzySearchMatch("hme", "home"),
        scoreFuzzySearchMatch("homr", "home"),
      ];

      for (var index = 1; index < scores.length; index++) {
        expect(scores[index - 1], greaterThan(scores[index]));
      }
    });

    test("orders fuzzy matches by quality and preserves ties", () {
      final inner = FakeSearchSource();
      final source = inner.ranked([
        SearchRankField(text: (result) => result.title, weight: 100),
      ]);
      addTearDown(source.dispose);
      final snapshots = <SearchSourceSnapshot>[];
      final subscription = source.snapshots.listen(snapshots.add);
      addTearDown(subscription.cancel);

      source.search(queryContext("home"));
      inner.emitSnapshot(
        readySnapshot(
          nodes: [
            resultNode("substring", title: "my home icon"),
            resultNode("prefix", title: "homepage"),
            resultNode("exact", title: "home"),
            resultNode("tie one", title: "home"),
            resultNode("tie two", title: "home"),
            resultNode("missing", title: "unrelated"),
          ],
        ),
      );

      expect(resultIds(snapshots.single), [
        "exact",
        "tie one",
        "tie two",
        "prefix",
        "substring",
      ]);
    });

    test("weights can make a secondary exact match win", () {
      final inner = FakeSearchSource();
      final source = inner.ranked([
        SearchRankField(text: (result) => result.title, weight: 1),
        SearchRankField(text: (result) => result.subtitle, weight: 10),
      ]);
      addTearDown(source.dispose);
      final snapshots = <SearchSourceSnapshot>[];
      final subscription = source.snapshots.listen(snapshots.add);
      addTearDown(subscription.cancel);

      source.search(queryContext("sword"));
      inner.emitSnapshot(
        readySnapshot(
          nodes: [
            resultNode("title", title: "sword", subtitle: "equipment"),
            resultNode("subtitle", title: "equipment", subtitle: "sword"),
          ],
        ),
      );

      expect(resultIds(snapshots.single), ["subtitle", "title"]);
    });

    test("ranks the answer to the initial query", () {
      final inner = FakeSearchSource();
      final source = inner.ranked([
        SearchRankField(text: (result) => result.title, weight: 1),
      ]);
      addTearDown(source.dispose);
      final snapshots = <SearchSourceSnapshot>[];
      final subscription = source.snapshots.listen(snapshots.add);
      addTearDown(subscription.cancel);

      source.initialize(queryContext("home"));
      inner.emitSnapshot(
        readySnapshot(nodes: [resultNode("sword"), resultNode("home")]),
      );

      expect(resultIds(snapshots.single), ["home"]);
    });

    test("recursively removes empty sections", () {
      final inner = FakeSearchSource();
      final source = inner.ranked([
        SearchRankField(text: (result) => result.title, weight: 1),
      ]);
      addTearDown(source.dispose);
      final snapshots = <SearchSourceSnapshot>[];
      final subscription = source.snapshots.listen(snapshots.add);
      addTearDown(subscription.cancel);

      source.search(queryContext("home"));
      inner.emitSnapshot(
        readySnapshot(
          nodes: [
            sectionNode("empty", [resultNode("sword")]),
            sectionNode("matching", [resultNode("home")]),
          ],
        ),
      );

      expect(snapshots.single.nodes, hasLength(1));
      expect(
        (snapshots.single.nodes.single as SearchSectionNode).id,
        "matching",
      );
    });
  });

  group("limited", () {
    test("limits depth first and removes empty sections", () {
      final inner = FakeSearchSource();
      final source = inner.limited((_) => 2);
      addTearDown(source.dispose);
      final snapshots = <SearchSourceSnapshot>[];
      final subscription = source.snapshots.listen(snapshots.add);
      addTearDown(subscription.cancel);

      source.initialize(queryContext("two"));
      inner.emitSnapshot(
        readySnapshot(
          nodes: [
            sectionNode("first", [resultNode("one"), resultNode("two")]),
            sectionNode("second", [resultNode("three")]),
          ],
        ),
      );

      expect(resultIds(snapshots.single), ["one", "two"]);
      expect(snapshots.single.nodes, hasLength(1));
    });

    test("resolves its limit from each query before child snapshots", () {
      final inner = FakeSearchSource();
      final source = inner.limited(
        (query) => query.normalizedQuery == "compact" ? 1 : 2,
      );
      addTearDown(source.dispose);
      final snapshots = <SearchSourceSnapshot>[];
      final subscription = source.snapshots.listen(snapshots.add);
      addTearDown(subscription.cancel);
      final snapshot = readySnapshot(
        nodes: [resultNode("one"), resultNode("two")],
      );

      source.initialize(queryContext("compact"));
      inner.emitSnapshot(snapshot);
      source.search(queryContext("expanded"));
      inner.emitSnapshot(snapshot);

      expect(resultIds(snapshots.first), ["one"]);
      expect(resultIds(snapshots.last), ["one", "two"]);
    });
  });

  group("distinct", () {
    test("keeps first duplicate across sections", () {
      final inner = FakeSearchSource();
      final source = inner.distinct();
      addTearDown(source.dispose);
      final snapshots = <SearchSourceSnapshot>[];
      final subscription = source.snapshots.listen(snapshots.add);
      addTearDown(subscription.cancel);

      inner.emitSnapshot(
        readySnapshot(
          nodes: [
            sectionNode("first", [resultNode("same")]),
            sectionNode("second", [resultNode("same"), resultNode("unique")]),
          ],
        ),
      );

      expect(resultIds(snapshots.single), ["same", "unique"]);
      final second = snapshots.single.nodes.last as SearchSectionNode;
      expect(second.children, hasLength(1));
    });
  });

  group("section", () {
    test("wraps nonempty snapshots and preserves empty snapshots", () {
      final inner = FakeSearchSource();
      final source = inner.inSection(id: "icons", title: (_) => "Icons");
      addTearDown(source.dispose);
      final snapshots = <SearchSourceSnapshot>[];
      final subscription = source.snapshots.listen(snapshots.add);
      addTearDown(subscription.cancel);

      source.initialize(queryContext("icons"));
      inner.emitSnapshot(readySnapshot(nodes: [resultNode("home")]));
      inner.emitSnapshot(readySnapshot(nodes: const []));

      final section = snapshots.first.nodes.single as SearchSectionNode;
      expect(section.id, "icons");
      expect(section.title, "Icons");
      expect(resultIds(snapshots.first), ["home"]);
      expect(snapshots.last.nodes, isEmpty);
    });

    test("resolves its title from each query", () {
      final inner = FakeSearchSource();
      final source = inner.inSection(
        id: "results",
        title: (query) => query.normalizedQuery,
      );
      addTearDown(source.dispose);
      final snapshots = <SearchSourceSnapshot>[];
      final subscription = source.snapshots.listen(snapshots.add);
      addTearDown(subscription.cancel);

      source.initialize(queryContext("First"));
      inner.emitSnapshot(readySnapshot(nodes: [resultNode("one")]));
      source.search(queryContext("Second"));
      inner.emitSnapshot(readySnapshot(nodes: [resultNode("two")]));

      expect(
        (snapshots.first.nodes.single as SearchSectionNode).title,
        "First",
      );
      expect(
        (snapshots.last.nodes.single as SearchSectionNode).title,
        "Second",
      );
    });
  });

  testWidgets("a late answer is never cached for the query that replaced it", (
    tester,
  ) async {
    final inner = FakeSearchSource();
    final source = inner.debounced(const Duration(milliseconds: 100)).cached();
    addTearDown(source.dispose);
    final snapshots = <SearchSourceSnapshot>[];
    final subscription = source.snapshots.listen(snapshots.add);
    addTearDown(subscription.cancel);

    source.search(queryContext("alpha"));
    await tester.pump(const Duration(milliseconds: 100));
    source.search(queryContext("beta"));
    inner.emitSnapshot(readySnapshot(nodes: [resultNode("alpha")]));
    source.search(queryContext("gamma"));
    source.search(queryContext("beta"));

    expect(snapshots, isEmpty);
  });

  testWidgets("one input's late answer leaves the other input's results", (
    tester,
  ) async {
    final local = FakeSearchSource();
    final remote = FakeSearchSource();
    final source = [
      local,
      remote.debounced(const Duration(milliseconds: 100)),
    ].merged();
    addTearDown(source.dispose);
    final snapshots = <SearchSourceSnapshot>[];
    final subscription = source.snapshots.listen(snapshots.add);
    addTearDown(subscription.cancel);
    source.initialize(SearchQueryContext.empty);

    source.search(queryContext("alpha"));
    await tester.pump(const Duration(milliseconds: 100));
    source.search(queryContext("beta"));
    local.emitSnapshot(readySnapshot(nodes: [resultNode("local beta")]));
    remote.emitSnapshot(errorSnapshot("Alpha failed"));
    remote.emitSnapshot(readySnapshot(nodes: [resultNode("remote alpha")]));

    expect(snapshots.last.status, SearchSourceStatus.loading);
    expect(snapshots.last.errorSummaries, isEmpty);
    expect(resultIds(snapshots.last), ["local beta"]);

    await tester.pump(const Duration(milliseconds: 100));
    remote.emitSnapshot(readySnapshot(nodes: [resultNode("remote beta")]));

    expect(snapshots.last.status, SearchSourceStatus.ready);
    expect(resultIds(snapshots.last), ["local beta", "remote beta"]);
  });

  test("rank before limit differs from limit before rank", () {
    final firstInner = FakeSearchSource();
    final secondInner = FakeSearchSource();
    final fields = [SearchRankField(text: (result) => result.title, weight: 1)];
    final rankThenLimit = firstInner.ranked(fields).limited((_) => 1);
    final limitThenRank = secondInner.limited((_) => 1).ranked(fields);
    addTearDown(rankThenLimit.dispose);

    addTearDown(limitThenRank.dispose);
    final rankedSnapshots = <SearchSourceSnapshot>[];
    final limitedSnapshots = <SearchSourceSnapshot>[];
    final firstSubscription = rankThenLimit.snapshots.listen(
      rankedSnapshots.add,
    );
    final secondSubscription = limitThenRank.snapshots.listen(
      limitedSnapshots.add,
    );
    addTearDown(firstSubscription.cancel);

    addTearDown(secondSubscription.cancel);

    rankThenLimit.search(queryContext("home"));
    limitThenRank.search(queryContext("home"));
    final snapshot = readySnapshot(
      nodes: [
        resultNode("weak", title: "my home icon"),
        resultNode("exact", title: "home"),
      ],
    );
    firstInner.emitSnapshot(snapshot);
    secondInner.emitSnapshot(snapshot);

    expect(resultIds(rankedSnapshots.single), ["exact"]);
    expect(resultIds(limitedSnapshots.single), ["weak"]);
  });
}

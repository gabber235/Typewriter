import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  test("the found ranges are shown with a gap for what is not read", () {
    final picker = _Picker()..candidates.answer({0}, total: 250);
    expect(picker.rows, hasLength(100));
    expect(picker.gaps.single.count, 100);
    expect(picker.last.status, SearchSourceStatus.ready);

    picker.candidates.answer({0, 2}, total: 250);
    expect(picker.rows, hasLength(150));
    expect(picker.last.nodes[100], isA<SearchGapNode>());
  });

  test("what the list shows and keeps reaches the candidates by their own "
      "row IDs", () {
    final picker = _Picker()..candidates.answer({0}, total: 250);
    final gap = picker.gaps.single.id;
    picker.source.demandRange(
      SearchDemand(
        visible: {picker.rows[90].result.id, gap},
        kept: {picker.rows[3].result.id},
      ),
    );
    final demand = picker.candidates.demands.single;
    expect(demand.visible, {"candidate-090", gap});
    expect(demand.kept, {"candidate-003"});
  });

  test("an order the candidates hold back is offered, and asking for it "
      "reaches them", () {
    final picker = _Picker()..candidates.answer({0}, total: 3);
    expect(picker.last.guidance, isEmpty);

    picker.candidates
      ..orderWaits = true
      ..answer({0}, total: 3);
    expect(picker.last.guidance.single.offersNewOrder, isTrue);

    picker.source.demandRange(
      SearchDemand(visible: {picker.rows.first.result.id}, newOrder: true),
    );
    expect(picker.candidates.demands.single.newOrder, isTrue);
  });

  test("rows found before stay when a later read fails", () {
    final picker = _Picker()
      ..candidates.answer({0}, total: 150)
      ..candidates.fail("The link dropped");
    expect(picker.last.status, SearchSourceStatus.error);
    expect(picker.last.errorSummaries.single.message, "The link dropped");
    expect(picker.last.accessLosses, isEmpty);
    expect(picker.rows, hasLength(100));
  });

  test("losing access takes back every row and ends the search", () {
    final picker = _Picker()..candidates.answer({0}, total: 150);
    final shown = [for (final row in picker.rows) row.result];
    picker.candidates.fail("Not allowed", lostAccess: true);

    expect(picker.last.status, SearchSourceStatus.error);
    expect(picker.last.errorSummaries.single.message, "Not allowed");
    expect(picker.last.nodes, isEmpty);
    expect(shown.every(picker.last.accessLosses.cover), isTrue);
    expect(picker.candidates.cancelled, isTrue);
  });

  test("a candidate this panel no longer has is not shown", () {
    final picker = _Picker()
      ..candidates.gone.add("candidate-003")
      ..candidates.answer({0}, total: 100);

    expect(picker.rows, hasLength(99));
    expect(picker.gaps, isEmpty);
  });

  test("a new query asks anew, and disposing the source releases the "
      "candidates", () {
    final picker = _Picker()..candidates.answer({0}, total: 150);
    picker.source.search(
      const SearchQueryContext(normalizedQuery: "dragon", selectors: []),
    );
    expect(picker.candidates.searches, ["", "dragon"]);
    expect(picker.rows, isEmpty);

    picker.source.dispose();
    expect(picker.candidates.disposed, isTrue);
  });

  test("any other callback is still watched on the Realm", () {
    final watched = <skir.CapabilityId>[];
    final other = skir.CapabilityId(value: "other");
    _bind(
        _Candidates(),
        capability: other,
        watchRealm: (request) {
          watched.add(request.capabilityId);
          return const Stream.empty();
        },
      ).source
      ..initialize(SearchQueryContext.empty)
      ..dispose();
    expect(watched, [other]);
  });
}

final _candidateSearch = skir.CapabilityId(value: "move/candidates/target");

PortableSearchBinding _bind(
  _Candidates candidates, {
  skir.CapabilityId? capability,
  Stream<skir.RealmPresentationSearchUpdate> Function(
    skir.RealmPresentationSearchRequest request,
  )?
  watchRealm,
}) {
  final row = inputExpression(SearchControlScenario.rowBinding);
  final id = capability ?? _candidateSearch;
  return SearchControlScenario(
    capabilities: [
      skir.CapabilityDefinition.createSearch(
        capabilityId: id,
        requestType: skir.TypeUse.wrapScalar(skir.ScalarKind.text),
        resultType: skir.TypeUse.wrapScalar(skir.ScalarKind.text),
      ),
    ],
    provider: skir.SearchProvider.createRealmCallback(
      capabilityId: id,
      payload: textLiteral(""),
      key: row,
      result: skir.SearchResultMapping(
        rowBinding: declareBinding(
          SearchControlScenario.rowBinding,
          textTemplate,
        ),
        keyBinding: declareBinding(
          SearchControlScenario.keyBinding,
          textTemplate,
        ),
        selectedValue: row,
        presentation: skir.PresentationNode.defaultInstance,
        label: row,
      ),
      selectors: const [],
    ),
  ).bind(candidateHost: candidates, watchRealm: watchRealm);
}

/// A search over [candidates] and what it shows.
final class _Picker {
  _Picker() {
    addTearDown(source.dispose);
    source.snapshots.listen(_snapshots.add);
    source.initialize(SearchQueryContext.empty);
  }

  final candidates = _Candidates();
  late final SearchSource source = _bind(candidates).source;
  final _snapshots = <SearchSourceSnapshot>[];

  SearchSourceSnapshot get last => _snapshots.last;
  List<SearchResultNode> get rows =>
      last.nodes.whereType<SearchResultNode>().toList();
  List<SearchGapNode> get gaps =>
      last.nodes.whereType<SearchGapNode>().toList();
}

/// Candidates `candidate-000` and on, answered when the test says so.
final class _Candidates extends ChangeNotifier
    implements PortableCandidates, PortableCandidateHost {
  static const _none = SearchRanges<skir.ResourceId>(
    size: 100,
    gapId: "candidates.gap",
    idOf: _rowId,
  );

  static String _rowId(skir.ResourceId candidate) => candidate.value;

  final searches = <String>[];
  final demands = <SearchDemand>[];
  final gone = <String>{};
  bool cancelled = false;
  bool disposed = false;

  @override
  SearchRanges<skir.ResourceId> ranges = _none;
  @override
  bool orderWaits = false;
  @override
  bool reading = false;
  @override
  String? failure;
  @override
  bool lostAccess = false;

  /// Holds the ranges [held] of [total] candidates.
  void answer(Set<int> held, {required int total}) {
    ranges = _none;
    for (final index in held) {
      final start = ranges.startOf(index);
      ranges = ranges.withRange(index, [
        for (
          var position = start;
          position < min(total, start + ranges.size);
          position++
        )
          skir.ResourceId(value: "candidate-${"$position".padLeft(3, "0")}"),
      ], total: total);
    }
    reading = false;
    failure = null;
    notifyListeners();
  }

  void fail(String message, {bool lostAccess = false}) {
    reading = false;
    failure = message;
    this.lostAccess = lostAccess;
    notifyListeners();
  }

  @override
  PortableCandidates? openCandidates(skir.CapabilityId capability) =>
      capability == _candidateSearch ? this : null;

  @override
  void search(String text) {
    searches.add(text);
    ranges = _none;
    reading = true;
    failure = null;
    cancelled = false;
    notifyListeners();
  }

  @override
  void cancel() => cancelled = true;

  @override
  void demand(SearchDemand demand) => demands.add(demand);

  @override
  skir.DataValue? rowOf(skir.ResourceId candidate) =>
      gone.contains(candidate.value)
      ? null
      : skir.DataValue.wrapStringValue(candidate.value);

  @override
  void dispose() {
    disposed = true;
    super.dispose();
  }
}

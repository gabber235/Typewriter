import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

const _invite = SearchAction("Invite", icon: "material-symbols:mail");

void main() {
  late FakeSearchSource opens;
  late FakeSearchSource creates;
  late FakeSearchSource invites;
  late SourceController search;

  setUp(() {
    opens = FakeSearchSource();
    creates = FakeSearchSource();
    invites = FakeSearchSource();
    search = SourceController(
      source: [
        opens.offering(openAction),
        creates.offering(createAction),
        invites.offering(_invite),
      ].merged(),
      baseSelectors: const [],
    );
    opens.emitSnapshot(readySnapshot(nodes: [resultNode("a page")]));
    creates.emitSnapshot(readySnapshot(nodes: [resultNode("a new page")]));
    invites.emitSnapshot(readySnapshot(nodes: [resultNode("a friend")]));
  });

  tearDown(() => search.dispose());

  for (final (query, results) in [
    ("", ["a page", "a new page", "a friend"]),
    ("action:Create", ["a new page"]),
    ("action:open", ["a page"]),
    ("action:Invite", ["a friend"]),
    ("NOT action:Create", ["a page", "a friend"]),
    ("action:Open OR action:Create", ["a page", "a new page"]),
    ("action:Unknown", <String>[]),
  ]) {
    test('"$query" leaves what has that action', () async {
      search.updateQuery(query);
      await pumpEventQueue();
      for (final (source, id) in [
        (opens, "a page"),
        (creates, "a new page"),
        (invites, "a friend"),
      ]) {
        if (results.contains(id)) {
          source.emitSnapshot(readySnapshot(nodes: [resultNode(id)]));
        }
      }
      await pumpEventQueue();

      expect(resultIds(search.snapshot), results);
    });
  }

  test("the filter offers the actions of the sources there are", () async {
    Future<List<String>> values(String partial) async =>
        (await search.completeSelector(
          SearchSelectorCompletionRequest(
            selectorId: searchActionSelector.id,
            partial: partial,
          ),
        )).values.map((value) => value.text).toList();

    expect(await values(""), unorderedEquals(["Open", "Create", "Invite"]));
    expect(await values("cr"), ["Create"]);
  });

  test("a source without values leaves those of the others complete", () async {
    final silent = CreateOrganizationSearchSource().offering(createAction);
    addTearDown(silent.dispose);
    final completed = await (silent as SearchSelectorCompletionSource)
        .completeSelector(
          const SearchSelectorCompletionRequest(selectorId: "tag", partial: ""),
        );
    expect(completed.values, isEmpty);
    expect(completed.exhaustive, isTrue);
  });

  for (final (query, left) in [
    ("action:Open", null),
    ("tag:a", "tag:a"),
    ("tag:a action:Open", "tag:a"),
    ("NOT action:Open OR tag:a", "tag:a"),
    ("NOT tag:a action:Open tag:b", "NOT tag:a tag:b"),
  ]) {
    test('the filters of "$query" beside its action', () {
      SearchSelectorExpression? filters(String query) =>
          SearchQueryReading.parse(
            query,
            definitions: const [
              searchActionSelector,
              KeyValueSelectorDefinition(id: "tag", key: "tag:"),
            ],
          ).context.selectorExpression;
      expect(
        filters(query)!.withoutActions,
        left == null ? null : filters(left),
      );
    });
  }
}

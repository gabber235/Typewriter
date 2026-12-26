import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  late ValueNotifier<AsyncValue<List<skir.Organization>>> organizations;
  late SearchSource source;
  late List<String> titles;

  setUp(() {
    organizations = ValueNotifier(AsyncData([organization("Writers of Ada")]));
    source = organizationsSearchSource(organizations);
    source.snapshots.listen((snapshot) => titles = _titles(snapshot));
    source.initialize(SearchQueryContext.empty);
    addTearDown(() {
      source.dispose();
      organizations.dispose();
    });
  });

  test("the start of every word is enough to find an organization", () async {
    source.search(queryContext("wri ada"));
    await pumpEventQueue();

    expect(titles, ["Writers of Ada"]);
  });

  test("creating an organization is found after the list changed", () async {
    organizations.value = AsyncData([
      organization("Writers of Ada"),
      organization("Dungeon Masters"),
    ]);
    source.search(queryContext("cre org"));
    await pumpEventQueue();

    expect(titles, ["Create Organization"]);
  });
}

List<String> _titles(SearchSourceSnapshot snapshot) => [
  for (final section in snapshot.nodes.whereType<SearchSectionNode>())
    for (final hit in section.children.whereType<SearchResultNode>())
      hit.result.title!,
];

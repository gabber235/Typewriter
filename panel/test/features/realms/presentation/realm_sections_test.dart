import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

/// The conformance extension brings Synthetic Board, a section with a page, and
/// Synthetic Store, one without.
void main() {
  final document = ExampleRealm.conformance.content.document;
  const shipped = ["Library", "Configurations", "Searches", "Tags"];
  const withBoard = [
    "Library",
    "Configurations",
    "Searches",
    "Synthetic Board",
    "Tags",
  ];

  Finder lines() => find.descendant(
    of: find.byType(RealmSectionsNavigator),
    matching: find.byType(ResourceItemChrome),
  );
  List<String> sections(WidgetTester tester) => [
    for (final line in tester.widgetList<ResourceItemChrome>(lines()))
      line.appearance.name,
  ];
  Future<PanelDriver> open(WidgetTester tester, {bool motion = false}) =>
      tester.pumpPanel([
        signedIn(ada, organization: acme),
        exampleRealm(definitions: ExampleRealm.conformance),
        window(const Size(1600, 1000)),
      ], motion: motion);

  testWidgets("the sidebar shows the sections that have a page", (
    tester,
  ) async {
    final all = [
      for (final entry in document.entries.values)
        if (document.catalog.isRealmSection(entry.content.configuration))
          document.catalog.appearanceOf(entry.content).name,
    ];
    expect(all, containsAll(["Game", "Synthetic Store", ...withBoard]));

    await open(tester);

    expect(sections(tester), withBoard);
  });

  testWidgets("every section in the sidebar opens its page", (tester) async {
    final panel = await open(tester);

    for (final name in sections(tester)) {
      await panel.tapOn(
        find.descendant(of: lines(), matching: find.text(name)),
      );
      final opened = skir.ResourceId(value: panel.routedResource!);
      final record = document.resource(opened)!;

      expect(document.catalog.appearanceOf(record).name, name);
      expect(
        panel.container.read(
          resourceSurfaceLayoutProvider(panel.world.requireRealm.scope, opened),
        ),
        isNot(ResourceSurfaceLayout.inspector),
        reason: "$name shows its page",
      );
    }
  });

  testWidgets("a section comes and goes with its extension while the others "
      "stay in every frame", (tester) async {
    final panel = await open(tester, motion: true);
    final realm = panel.world.requireRealm;
    final library = tester.element(lines().first);
    Future<void> serve(CheckedEditorCatalog catalog) async {
      realm.serve(document.copyWith(catalog: catalog));
      for (var frame = 0; frame < 30; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        expect(sections(tester), containsAllInOrder(shipped));
      }
    }

    await serve(ExampleRealm.shipped.catalog);
    expect(sections(tester), shipped);

    await serve(ExampleRealm.conformance.catalog);
    expect(sections(tester), withBoard);
    expect(tester.element(lines().first), same(library));
  });
}

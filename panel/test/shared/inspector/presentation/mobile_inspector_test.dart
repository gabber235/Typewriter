import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

final _scope = AuthoringScope(
  organizationId: acme.organizationId,
  realmId: skir.recordId("realm_instance:main"),
);

skir.ResourceId _named(String part) =>
    ExampleRealm.named.firstWhere((it) => it.$1.contains(part)).$2;

/// The sheet of the inspector on the real definitions of the engine.
void main() {
  Future<PanelDriver> openHome(WidgetTester tester, Size size) =>
      tester.pumpPanel(
        [signedIn(ada, organization: acme), exampleRealm(), window(size)],
        at: PanelLocation.route(
          const RealmRouteTree().surface(_scope, const SurfaceTarget.home()),
        ),
      );

  void open(PanelDriver panel, String place) => unawaited(
    panel.container
        .read(realmSurfaceNavigationProvider)
        .open(_scope, _named(place)),
  );

  Future<void> rest(WidgetTester tester) async {
    for (var frame = 0; frame < 30; frame++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  testWidgets("the sheet opens for the page that a person goes to", (
    tester,
  ) async {
    final panel = await openHome(tester, const Size(390, 844));

    open(panel, "Who is where");
    await rest(tester);

    expect(panel.container.read(hasInspectableSelectionProvider), isTrue);
    expect(panel.inspector.isOpen, isTrue);
  });

  for (var seed = 0; seed < 12; seed++) {
    testWidgets("however quickly a person goes on, the sheet is there for what "
        "is selected and never without it, $seed", (tester) async {
      final random = Random(seed);
      final panel = await openHome(tester, Size(seed.isEven ? 640 : 390, 700));
      Selection selection() => panel.container.read(selectionProvider.notifier);
      void select(String what) => selection().selectAll([
        AuthoringResourceIdentifier.inScope(_scope, _named(what)),
      ]);
      final acts = <String, VoidCallback>{
        "open a page": () => open(panel, "Who is where"),
        "open another page": () => open(panel, "Arrival at the quay"),
        "open the library": () => open(panel, "Library: "),
        "select an element": () => select("keeper_thanks"),
        "select what has no inspector": () => select("Library: "),
        "select what still loads": () =>
            selection().selectAll([LoadingSelectableIdentifier("late")]),
        "select nothing": () => selection().clear(),
      };
      final did = <String>[];
      for (var round = 0; round < 5; round++) {
        for (var quick = random.nextInt(3); quick >= 0; quick--) {
          final act = acts.keys.elementAt(random.nextInt(acts.length));
          final frame = [16, 33, 100][random.nextInt(3)];
          final frames = random.nextInt(8);
          did.add("$act, $frames frames of $frame ms");
          acts[act]!();
          for (var passed = 0; passed < frames; passed++) {
            await tester.pump(Duration(milliseconds: frame));
          }
        }
        await rest(tester);
        expect(
          panel.inspector.isOpen,
          panel.container.read(hasInspectableSelectionProvider),
          reason: did.join("; "),
        );
      }
    });
  }
}

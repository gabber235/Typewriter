import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

/// The inspector on the definitions the engine and its extensions publish.
void main() {
  testWidgets("a field is named the way a person says it", (tester) async {
    await _inspect(tester, "Simple Message Action Entry: keeper_thanks");

    for (final (said, written) in [
      ("Refused", "refused"),
      ("Triggers", "triggers"),
      ("Message", "message"),
    ]) {
      expect(find.text(said), findsWidgets);
      expect(find.text(written), findsNothing);
    }
  });

  testWidgets("a value that holds one thing shows as that one thing", (
    tester,
  ) async {
    await _inspect(tester, "Variable: coins");

    expect(find.text("Default"), findsOneWidget);
    expect(find.text("Value"), findsNothing);
    expect(find.text("25"), findsOneWidget);
  });
}

/// Opens the example realm at the resource [named] so, with it selected.
Future<PanelDriver> _inspect(WidgetTester tester, String named) {
  final resource = {
    for (final (name, resource) in ExampleRealm.named) name: resource,
  }[named]!;
  return tester.pumpPanel(
    [
      signedIn(ada, organization: acme),
      exampleRealm(),
      selected([AuthoringResourceIdentifier.inScope(_scope, resource)]),
    ],
    at: PanelLocation.route(
      const RealmRouteTree().surface(
        _scope,
        ExampleRealm.document.open(resource),
      ),
    ),
  );
}

final _scope = AuthoringScope(
  organizationId: acme.organizationId,
  realmId: skir.recordId("realm_instance:main"),
);

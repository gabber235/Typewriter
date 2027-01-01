import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  testWidgets("what a value reads as shows every layer with its condition and "
      "its book, down to what is saved", (tester) async {
    final fixture = InspectorFixture(layered: true);
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      fixture,
    ]);
    final workspace = await panel.openEditing();
    final opened = <skir.ResourceId>[];
    await panel.inspect(fixture.subject, workspace, openResource: opened.add);
    await panel.settle();

    expect(find.text("While raid"), findsOneWidget);
    expect(find.text("What is saved, or this default"), findsOneWidget);
    expect(
      tester.getTopLeft(find.text("Halt")).dy,
      lessThan(tester.getTopLeft(find.text("Welcome")).dy),
    );

    final document = workspace.document;
    await panel.tapOn(
      find.text(
        "${document.nameOf(fixture.shared)} in ${document.nameOf(fixture.subject)}",
      ),
    );
    expect(opened, [fixture.shared]);
  });
}

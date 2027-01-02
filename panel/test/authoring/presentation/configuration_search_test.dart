import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  testWidgets("one of many configurations is found by what it is or sets", (
    tester,
  ) async {
    final fixture = InspectorFixture(
      unused: [
        "Boss bar",
        for (var index = 0; index < ChoiceMenu.glance; index++) "Sign $index",
      ],
    );
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      fixture,
    ]);
    await panel.inspect(fixture.subject, await panel.openEditing());
    await panel.settle();
    Future<void> look(String words) =>
        panel.field("Find a configuration").enter(words);

    await look("boss");
    expect(find.text("Boss bar"), findsOneWidget);
    expect(find.text("Sign 1"), findsNothing);
    expect(find.text("Dialogue"), findsNothing);

    await look("prefix");
    expect(find.text("Dialogue"), findsWidgets);
    expect(find.text("Boss bar"), findsNothing);

    await look("nobody made this");
    expect(
      find.text("No configuration here has “nobody made this” in it."),
      findsOneWidget,
    );
  });

  testWidgets("a configuration that was opened and left empty closes again", (
    tester,
  ) async {
    final fixture = InspectorFixture(unused: const ["Boss bar"]);
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      fixture,
    ]);
    await panel.inspect(fixture.subject, await panel.openEditing());
    await panel.settle();

    await panel.tapOn(find.bySemanticsLabel("Configure Boss bar"));
    final close = find.byTooltip("Close Boss bar");
    expect(close, findsOneWidget);

    await panel.tapOn(close);
    expect(close, findsNothing);
    expect(find.bySemanticsLabel("Configure Boss bar"), findsOneWidget);
  });
}

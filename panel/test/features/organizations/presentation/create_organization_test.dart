import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  testWidgets("a user who creates an organization lands in it, by keyboard "
      "alone", (tester) async {
    final panel = await tester.pumpPanel([
      signedIn(ada),
      userService(FakeUserService()),
    ]);
    await panel.eventually(
      () => expect(panel.shows("New organization"), isTrue),
    );

    await panel.press(LogicalKeyboardKey.keyN);
    await panel.eventually(() => expect(panel.field("Name").exists, isTrue));
    await panel.field("Name").type("night market");
    expect(panel.shows("People will see Night Market."), isTrue);
    await tester.testTextInput.receiveAction(TextInputAction.done);

    await panel.eventually(
      () => expect(panel.path, startsWith("/organization/night_market")),
    );
    await panel.settle();
  });

  testWidgets("a name that is too short cannot be created", (tester) async {
    final panel = await tester.pumpPanel([
      signedIn(ada),
      userService(FakeUserService()),
    ]);
    await panel.eventually(
      () => expect(panel.shows("New organization"), isTrue),
    );

    await panel.press(LogicalKeyboardKey.keyN);
    await panel.eventually(() => expect(panel.field("Name").exists, isTrue));
    await panel.field("Name").type("ab");

    expect(panel.shows("One more letter."), isTrue);
    expect(semanticsButton("Create").isEnabled, isFalse);
  });

  final names = {
    "": "Letters and numbers. A space becomes an underscore.",
    "a": "Two more letters.",
    "ab": "One more letter.",
    "_abc": "Start with a letter or a number.",
    "abc_": "Now end with a letter or a number.",
    "abc": null,
    "night_market_2": null,
  };
  for (final MapEntry(key: name, value: needs) in names.entries) {
    test("an organization called \"$name\" needs ${needs ?? "nothing"}", () {
      expect(organizationNameNeeds(name), needs);
    });
  }
}

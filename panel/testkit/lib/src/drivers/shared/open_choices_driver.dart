import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/src/drivers/component_driver.dart";

/// The open list of a dropdown, which a person searches by typing.
final class OpenChoicesDriver extends ComponentDriver {
  OpenChoicesDriver(WidgetTester tester)
    : super(tester, find.byType(ChoiceMenu));

  /// The choice that reads [name].
  Finder choice(String name) =>
      this.within(find.text(name, findRichText: true));

  Future<void> search(String query) async {
    tester.testTextInput.enterText(query);
    await settle();
  }

  /// Searches for [name] and takes it.
  Future<void> choose(String name) async {
    await search(name);
    await tester.tap(choice(name).hitTestable().first);
    await settle();
  }
}

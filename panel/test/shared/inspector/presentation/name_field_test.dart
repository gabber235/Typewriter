import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  testWidgets("leaving the name alone keeps the one somebody else gave "
      "meanwhile", (tester) async {
    final name = ValueNotifier("");
    addTearDown(name.dispose);
    final given = <String>[];
    final panel = await tester.showComponent(
      Column(
        children: [
          ValueListenableBuilder(
            valueListenable: name,
            builder: (context, value, _) =>
                NameField(name: value, onRenamed: given.add),
          ),
          const EditorTextField(semanticLabel: "Message"),
        ],
      ),
    );
    await tester.tap(find.byType(NameField));
    await panel.settle();
    expect(panel.field("Name").isFocused, isTrue);

    name.value = "Harbor";
    await panel.settle();
    await panel.press(LogicalKeyboardKey.tab);
    await panel.settle();

    expect(panel.field("Name").isFocused, isFalse);
    expect(given, isEmpty);
    expect(panel.field("Name").value, "Harbor");
  });

  testWidgets("a mark does not hide where the keyboard is", (tester) async {
    const wrong = Color(0xFFB00020);
    final panel = await tester.showComponent(
      NameField(name: "Harbor", mark: wrong, onRenamed: (_) {}),
    );
    Well well() => tester.widget<Well>(find.byType(Well));
    expect(well().mark, wrong);
    expect(well().ring, isNull);

    await panel.press(LogicalKeyboardKey.tab);
    expect(well().mark, wrong);
    expect(well().ring, isNotNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
}

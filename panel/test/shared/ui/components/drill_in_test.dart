import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  Widget place(String page, int depth, {Widget? beside}) => MaterialApp(
    home: Material(
      child: Row(
        children: [
          SizedBox(
            width: 200,
            child: DrillIn(
              page: page,
              depth: depth,
              child: Focus(child: Text(page)),
            ),
          ),
          ?beside,
        ],
      ),
    ),
  );

  FocusNode? focused() => FocusManager.instance.primaryFocus;
  bool on(WidgetTester tester, String page) =>
      Focus.of(tester.element(find.text(page))) == focused();

  testWidgets("the keyboard goes along to the page that comes", (tester) async {
    await tester.pumpWidget(place("Library", 0));
    Focus.of(tester.element(find.text("Library"))).requestFocus();
    await tester.pump();

    await tester.pumpWidget(place("Atlas", 1));
    await tester.pumpAndSettle();

    expect(find.text("Library"), findsNothing);
    expect(on(tester, "Atlas"), isTrue);
  });

  testWidgets("what took the keyboard meanwhile keeps it", (tester) async {
    final field = FocusNode();
    addTearDown(field.dispose);
    final beside = SizedBox(width: 200, child: TextField(focusNode: field));
    await tester.pumpWidget(place("Library", 0, beside: beside));
    Focus.of(tester.element(find.text("Library"))).requestFocus();
    await tester.pump();

    field.requestFocus();
    await tester.pumpWidget(place("Atlas", 1, beside: beside));
    await tester.pumpAndSettle();

    expect(focused(), field);
  });

  testWidgets("turning back halfway leaves one page", (tester) async {
    await tester.pumpWidget(place("Library", 0));
    await tester.pumpWidget(place("Atlas", 1));
    await tester.pump(const Duration(milliseconds: 90));
    await tester.pumpWidget(place("Library", 0));
    await tester.pump(const Duration(milliseconds: 90));
    await tester.pumpWidget(place("Atlas", 1));
    await tester.pumpAndSettle();

    expect(find.text("Atlas"), findsOneWidget);
    expect(find.text("Library"), findsNothing);
  });
}

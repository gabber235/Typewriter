import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  Future<void> showError(WidgetTester tester, Size size) =>
      tester.showComponent(
        SizedBox.fromSize(
          size: size,
          child: const ErrorScreen(
            title: "Realm unavailable",
            details: "TimeoutException",
          ),
        ),
      );

  testWidgets("a large place gives an error room, with its details apart", (
    tester,
  ) async {
    await showError(tester, const Size(760, 560));

    expect(find.textContaining("Try again in a moment"), findsOne);
    expect(
      find.ancestor(
        of: find.text("TimeoutException"),
        matching: find.byType(Well),
      ),
      findsOne,
    );
    expect(find.text("Copy details"), findsOne);
  });

  testWidgets("a small place shows the details instead of the advice", (
    tester,
  ) async {
    await showError(tester, const Size(360, 240));

    expect(find.textContaining("Try again in a moment"), findsNothing);
    expect(find.text("TimeoutException"), findsOne);
    expect(find.byType(Well), findsNothing);
    expect(find.text("Copy details"), findsOne);
    expect(tester.takeException(), isNull);
  });
}

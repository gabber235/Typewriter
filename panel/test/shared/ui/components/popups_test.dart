import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

final _opensDialog = Builder(
  builder: (context) => Button(
    label: "Open",
    strength: ButtonStrength.plain,
    onPressed: () => showAdvancedDialog<void>(
      context: context,
      builder: (_) => Dialog(
        child: Button(
          label: "Inside",
          strength: ButtonStrength.plain,
          autofocus: true,
          onPressed: () {},
        ),
      ),
    ),
  ),
);

void main() {
  testWidgets("Escape in a Normal mode dialog clears the selection first", (
    tester,
  ) async {
    final selected = TestSelectableIdentifier(id: "selected");
    final panel = await tester.pumpPanel(
      const [],
      at: PanelLocation.component(_opensDialog),
    );
    panel.container.read(selectionProvider.notifier).selectAll([selected]);

    await tester.tap(find.text("Open"));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    expect(panel.container.read(selectionProvider), isEmpty);
    expect(find.text("Inside"), findsOneWidget);
  });

  // Widgetbook shows the panel inside an app of its own, which knows neither
  // the panel's theme nor its texts.
  testWidgets("a dialog stays inside the panel when another app holds it", (
    tester,
  ) async {
    final stage = PanelStage(
      const [],
      at: PanelLocation.component(_opensDialog),
    );
    await tester.pumpWidget(
      WidgetsApp(
        color: Colors.black,
        pageRouteBuilder: <T>(settings, builder) => PageRouteBuilder<T>(
          settings: settings,
          pageBuilder: (context, _, _) => builder(context),
        ),
        home: stage,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text("Open"));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(
      find.descendant(
        of: find.byType(MaterialApp),
        matching: find.text("Inside"),
      ),
      findsOneWidget,
    );
  });
}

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

  group("the keys of the main action", () {
    late int answers;
    late ValueNotifier<bool> available;

    Future<void> open(WidgetTester tester, {Widget? content}) async {
      answers = 0;
      available = ValueNotifier(true);
      addTearDown(available.dispose);
      await tester.pumpPanel(
        const [],
        at: PanelLocation.component(
          Builder(
            builder: (context) => Button(
              label: "Open",
              onPressed: () => showAdvancedDialog<void>(
                context: context,
                builder: (_) => AlertDialog(
                  content: content,
                  actions: [
                    Button(label: "Stay", onPressed: () => answers += 100),
                    ValueListenableBuilder(
                      valueListenable: available,
                      builder: (_, available, _) => Button(
                        label: "Leave",
                        strength: ButtonStrength.solid,
                        onPressed: available ? () => answers++ : null,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text("Open"));
      await tester.pumpAndSettle();
    }

    Future<void> pressKeys(WidgetTester tester) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
      await tester.pumpAndSettle();
    }

    testWidgets("press the solid button when nothing has the focus", (
      tester,
    ) async {
      await open(tester);
      await pressKeys(tester);
      expect(answers, 1);
    });

    testWidgets("press it while typing", (tester) async {
      await open(tester, content: const TextField(autofocus: true));
      await tester.enterText(find.byType(TextField), "a name");
      await pressKeys(tester);
      expect(answers, 1);
    });

    testWidgets("do nothing while it is unavailable", (tester) async {
      await open(tester);
      available.value = false;
      await tester.pumpAndSettle();
      await pressKeys(tester);
      expect(answers, 0);
    });

    testWidgets("leave the buttons of other content alone", (tester) async {
      await open(
        tester,
        content: NotDialogMainAction(
          child: Button(
            label: "Creator",
            strength: ButtonStrength.solid,
            onPressed: () => answers += 10,
          ),
        ),
      );
      await pressKeys(tester);
      expect(answers, 1);
    });

    testWidgets("stand on the solid button", (tester) async {
      await open(tester);
      expect(
        find.descendant(
          of: find.widgetWithText(Button, "Leave"),
          matching: find.byType(CommandKeysDisplay),
        ),
        findsOneWidget,
      );
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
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

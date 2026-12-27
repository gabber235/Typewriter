import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  group("moving between fields", () {
    late TextEditingController name;
    late TextEditingController town;
    setUp(() {
      name = TextEditingController(text: "Mira");
      town = TextEditingController(text: "Harbor");
    });
    tearDown(() {
      name.dispose();
      town.dispose();
    });

    Future<PanelDriver> show(WidgetTester tester) => tester.showComponent(
      SizedBox(
        width: 300,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            EditorTextField(controller: name, semanticLabel: "Name"),
            EditorTextField(controller: town, semanticLabel: "Town"),
          ],
        ),
      ),
    );
    InteractionMode mode(PanelDriver panel) =>
        panel.container.read(currentInteractionModeProvider);

    testWidgets("Tab only stands on a field, and Enter goes in", (
      tester,
    ) async {
      final panel = await show(tester);

      await panel.press(LogicalKeyboardKey.tab);
      expect(mode(panel), isA<NormalMode>());
      await panel.press(LogicalKeyboardKey.tab);
      expect(mode(panel), isA<NormalMode>());

      await panel.press(LogicalKeyboardKey.enter);
      expect(mode(panel), isA<InsertMode>());
      expect(panel.field("Town").isFocused, isTrue);
    });

    testWidgets("Tab while typing carries the typing on with the text "
        "selected", (tester) async {
      final panel = await show(tester);
      await panel.press(LogicalKeyboardKey.tab);
      await panel.press(LogicalKeyboardKey.enter);
      tester.testTextInput.enterText("Mirabel");
      await panel.settle();

      await panel.press(LogicalKeyboardKey.tab);

      expect(name.text, "Mirabel");
      expect(mode(panel), isA<InsertMode>());
      expect(panel.field("Town").isFocused, isTrue);
      expect(town.selection.textInside(town.text), "Harbor");
    });

    testWidgets("Escape keeps what was typed and stands on the field", (
      tester,
    ) async {
      final panel = await show(tester);
      await panel.press(LogicalKeyboardKey.tab);
      await panel.press(LogicalKeyboardKey.enter);
      tester.testTextInput.enterText("Mirabel");
      await panel.settle();

      await panel.press(LogicalKeyboardKey.escape);

      expect(name.text, "Mirabel");
      expect(mode(panel), isA<NormalMode>());
      expect(panel.field("Name").isFocused, isFalse);
    });
  });

  testWidgets("going into a field selects its text only where it asks for "
      "that", (tester) async {
    final line = TextEditingController(text: "30");
    final story = TextEditingController(text: "Harbor");
    addTearDown(line.dispose);
    addTearDown(story.dispose);
    final panel = await tester.showComponent(
      Column(
        children: [
          EditorTextField(
            controller: line,
            semanticLabel: "Delay",
            entry: const TextEntry(selectsAll: true),
          ),
          EditorTextField(controller: story, semanticLabel: "Town"),
        ],
      ),
    );
    await panel.press(LogicalKeyboardKey.tab);
    await panel.press(LogicalKeyboardKey.enter);
    expect(line.selection.textInside(line.text), "30");

    for (final typed in ["4", "45"]) {
      tester.testTextInput.updateEditingValue(
        TextEditingValue(
          text: typed,
          selection: TextSelection.collapsed(offset: typed.length),
        ),
      );
      await panel.settle();
      expect(line.selection, TextSelection.collapsed(offset: typed.length));
    }

    await panel.press(LogicalKeyboardKey.escape);
    await panel.press(LogicalKeyboardKey.tab);
    await panel.press(LogicalKeyboardKey.enter);
    expect(story.selection.isCollapsed, isTrue);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets("a field that cannot change is stood on and copied, never gone "
      "into", (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == "Clipboard.setData") {
          final data = call.arguments as Map<Object?, Object?>;
          copied = data["text"] as String?;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final panel = await tester.showComponent(
      const EditorTextField(
        text: "old_fisherman",
        semanticLabel: "Identifier",
        readOnly: true,
      ),
    );

    await panel.tapOn(find.byType(EditorTextField));
    expect(panel.field("Identifier").isFocused, isFalse);
    await panel.press(LogicalKeyboardKey.enter);
    expect(panel.field("Identifier").isFocused, isFalse);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pump(const Duration(milliseconds: 300));
    expect(copied, "old_fisherman");
    expect(panel.shows("Copied"), isTrue);
    await tester.pump(const Duration(seconds: 2));
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets("a field for several things tells what each of them holds", (
    tester,
  ) async {
    final panel = await tester.showComponent(
      const EditorTextField(
        semanticLabel: "Pause",
        look: FieldLook(
          card: DifferingValues([
            (owner: "Fisherman", value: "4"),
            (owner: "Baker", value: "12"),
            (owner: "Guard", value: "12"),
            (owner: "Merchant", value: null),
          ]),
        ),
      ),
    );
    final both = find.text("Baker, Guard");
    expect(both, findsNothing);
    await panel.press(LogicalKeyboardKey.tab);
    expect(both, findsOne);
    expect(find.text("Empty"), findsOne);
    await panel.press(LogicalKeyboardKey.enter);
    expect(both, findsOne, reason: "they matter most while typing");
    await panel.press(LogicalKeyboardKey.escape);
    expect(both, findsOne);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  for (final (name, look) in const [
    ("an error", FieldLook(error: "Taken")),
    ("a warning", FieldLook(warning: "Short")),
  ]) {
    testWidgets("$name does not hide where the keyboard is", (tester) async {
      final panel = await tester.showComponent(
        EditorTextField(semanticLabel: "Name", look: look),
      );
      Color? ring() => tester.widget<Well>(find.byType(Well)).ring;
      Color? mark() => tester.widget<Well>(find.byType(Well)).mark;
      final marked = mark();
      expect(marked, isNotNull);
      expect(ring(), isNull);

      await panel.press(LogicalKeyboardKey.tab);
      expect(ring(), isNotNull);
      expect(ring(), isNot(marked));
      expect(mark(), marked);
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
  }

  for (final (from, to) in const [
    (Size(1136, 900), Size(340, 600)),
    (Size(340, 600), Size(1136, 900)),
  ]) {
    testWidgets("a field can still be typed into after the window goes from "
        "${from.width} to ${to.width} wide", (tester) async {
      final text = TextEditingController();
      addTearDown(text.dispose);
      final panel = await tester.pumpPanel(
        [window(from)],
        at: PanelLocation.component(
          EditorTextField(controller: text, semanticLabel: "Name"),
        ),
      );
      await tester.tap(find.byType(EditorTextField));
      await panel.settle();
      tester.testTextInput.enterText("Mi");
      await panel.settle();
      expect(text.text, "Mi");

      tester.view.physicalSize = to;
      await panel.settle();
      tester.testTextInput.enterText("Mira");
      await panel.settle();

      expect(text.text, "Mira");
    });
  }

  testWidgets("dismiss is handled only while the inner input is focused", (
    tester,
  ) async {
    final controller = InputFieldController();
    addTearDown(controller.dispose);
    var inputDismissals = 0;
    var ancestorDismissals = 0;
    var ancestorCancellations = 0;

    await tester.pumpPanel(
      const [],
      at: PanelLocation.component(
        Actions(
          actions: {
            DismissIntent: CallbackAction<DismissIntent>(
              onInvoke: (_) => ancestorDismissals++,
            ),
            CancelIntent: CallbackAction<CancelIntent>(
              onInvoke: (_) => ancestorCancellations++,
            ),
          },
          child: InputFieldContainer(
            controller: controller,
            onDismiss: () => inputDismissals++,
            child: Focus(
              focusNode: controller.inputFocusNode,
              child: const SizedBox.shrink(),
            ),
          ),
        ),
      ),
    );

    controller.requestSurroundingFocus();
    await tester.pump();
    Actions.invoke(controller.inputFocusNode.context!, const DismissIntent());

    expect(inputDismissals, 0);
    expect(ancestorDismissals, 1);

    controller.requestInputFocus();
    await tester.pump();
    Actions.invoke(controller.inputFocusNode.context!, const DismissIntent());

    expect(inputDismissals, 1);
    expect(ancestorDismissals, 1);

    Actions.invoke(controller.inputFocusNode.context!, const CancelIntent());

    expect(inputDismissals, 1);
    expect(ancestorCancellations, 1);
  });

  testWidgets("Enter starts editing, and then belongs to the text", (
    tester,
  ) async {
    final controller = InputFieldController();
    addTearDown(controller.dispose);
    await tester.pumpPanel(
      const [],
      at: PanelLocation.component(
        InputFieldContainer(
          controller: controller,
          child: Focus(
            focusNode: controller.inputFocusNode,
            child: const SizedBox.shrink(),
          ),
        ),
      ),
    );
    controller.requestSurroundingFocus();
    await tester.pump();

    expect(await tester.sendKeyEvent(LogicalKeyboardKey.numpadEnter), isTrue);
    await tester.pump();
    expect(controller.inputFocusNode.hasPrimaryFocus, isTrue);

    expect(
      await tester.sendKeyEvent(LogicalKeyboardKey.numpadEnter),
      isFalse,
      reason: "A key the panel handles never becomes a new line",
    );
  });

  testWidgets("endInteraction only ends the controller interaction", (
    tester,
  ) async {
    final first = InputFieldController();
    final second = InputFieldController();
    addTearDown(first.dispose);
    addTearDown(second.dispose);

    final panel = await tester.pumpPanel(
      const [],
      at: PanelLocation.component(
        Column(
          children: [
            InputFieldContainer(
              controller: first,
              child: Focus(
                focusNode: first.inputFocusNode,
                child: const SizedBox.shrink(),
              ),
            ),
            InputFieldContainer(
              controller: second,
              child: Focus(
                focusNode: second.inputFocusNode,
                child: const SizedBox.shrink(),
              ),
            ),
          ],
        ),
      ),
    );

    first.surroundingFocusNode.requestFocus();
    await tester.pump();
    Actions.invoke(first.inputFocusNode.context!, const ActivateIntent());
    await tester.pump();

    expect(
      panel.container.read(currentInteractionModeProvider),
      isA<InsertMode>(),
    );

    second.endInteraction();
    await tester.pump();

    expect(
      panel.container.read(currentInteractionModeProvider),
      isA<InsertMode>(),
    );

    first.endInteraction();
    await tester.pump();

    expect(
      panel.container.read(currentInteractionModeProvider),
      isA<NormalMode>(),
    );
  });

  testWidgets("conditional removal restores normal mode after teardown", (
    tester,
  ) async {
    final controller = InputFieldController();
    addTearDown(controller.dispose);
    late StateSetter setState;
    var visible = true;

    final panel = await tester.pumpPanel(
      const [],
      at: PanelLocation.component(
        StatefulBuilder(
          builder: (context, update) {
            setState = update;
            if (!visible) return const SizedBox.shrink();
            return InputFieldContainer(
              controller: controller,
              child: Focus(
                focusNode: controller.inputFocusNode,
                child: const SizedBox.shrink(),
              ),
            );
          },
        ),
      ),
    );

    controller.requestInputFocus();
    await tester.pump();
    expect(
      panel.container.read(currentInteractionModeProvider),
      isA<InsertMode>(),
    );

    setState(() => visible = false);
    await tester.pump();
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(
      panel.container.read(currentInteractionModeProvider),
      isA<NormalMode>(),
    );
  });

  testWidgets("stale unregister preserves a replacement registration", (
    tester,
  ) async {
    final panel = await tester.pumpPanel(
      const [],
      at: const PanelLocation.component(SizedBox.shrink()),
    );
    final coordinator = panel.container.read(inputFieldModeCoordinatorProvider);
    final staleInput = FocusNode();
    final staleSurrounding = FocusNode();
    final currentInput = FocusNode();
    final currentSurrounding = FocusNode();

    addTearDown(staleInput.dispose);
    addTearDown(staleSurrounding.dispose);
    addTearDown(currentInput.dispose);
    addTearDown(currentSurrounding.dispose);

    final unregisterStale = coordinator.register(
      id: "shared",
      inputFocusNode: staleInput,
      surroundingFocusNode: staleSurrounding,
    );
    final unregisterCurrent = coordinator.register(
      id: "shared",
      inputFocusNode: currentInput,
      surroundingFocusNode: currentSurrounding,
    );
    coordinator.begin("shared");

    unregisterStale();
    await tester.pump();
    expect(
      panel.container.read(currentInteractionModeProvider),
      isA<InsertMode>(),
    );

    unregisterCurrent();
    await tester.pump();
    expect(
      panel.container.read(currentInteractionModeProvider),
      isA<NormalMode>(),
    );
  });

  testWidgets("deferred unregister is safe after provider disposal", (
    tester,
  ) async {
    final panel = await tester.pumpPanel(
      const [],
      at: const PanelLocation.component(SizedBox.shrink()),
    );
    final coordinator = panel.container.read(inputFieldModeCoordinatorProvider);
    final input = FocusNode();
    final surrounding = FocusNode();
    addTearDown(input.dispose);
    addTearDown(surrounding.dispose);

    final unregister = coordinator.register(
      id: "disposed",
      inputFocusNode: input,
      surroundingFocusNode: surrounding,
    );
    coordinator.begin("disposed");

    unregister();
    await tester.pumpWidget(const SizedBox.shrink());

    expect(tester.takeException(), isNull);
  });
}

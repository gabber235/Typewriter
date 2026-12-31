import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  for (final dismissal in ["button", "escape", "outside", "back"]) {
    testWidgets("popup restores focus after $dismissal dismissal", (
      tester,
    ) async {
      final trigger = FocusNode();
      addTearDown(trigger.dispose);
      await tester.pumpPanel(
        const [],
        at: PanelLocation.component(
          Scaffold(
            body: Align(
              alignment: Alignment.topRight,
              child: AnchoredPopup(
                targetAnchor: Alignment.bottomRight,
                popupAnchor: Alignment.topRight,
                builder: (context, show) => Button(
                  label: "Open",
                  strength: ButtonStrength.plain,
                  focusNode: trigger,
                  onPressed: show,
                ),
                popupBuilder: (context, close) => SizedBox(
                  width: 300,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const TextField(autofocus: true),
                      Button(
                        label: "Close popup",
                        strength: ButtonStrength.plain,
                        onPressed: close,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      trigger.requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);

      await tester.pumpAndSettle();
      expect(find.text("Close popup"), findsOneWidget);
      expect(trigger.hasFocus, isFalse);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(trigger.hasFocus, isFalse);

      switch (dismissal) {
        case "button":
          await tester.tap(find.text("Close popup"));
        case "escape":
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        case "outside":
          await tester.tapAt(const Offset(10, 500));
        case "back":
          await tester.binding.handlePopRoute();
      }
      await tester.pumpAndSettle();
      expect(find.text("Close popup"), findsNothing);
      expect(find.text("Open"), findsOneWidget);
      expect(trigger.hasFocus, isTrue);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets("preview preserves typing and promotion retains content", (
    tester,
  ) async {
    final popup = AnchoredPopupController();
    final editor = FocusNode();
    final controller = TextEditingController();
    addTearDown(popup.dispose);
    addTearDown(editor.dispose);
    addTearDown(controller.dispose);
    await tester.pumpPanel(
      const [],
      at: PanelLocation.component(
        Scaffold(
          body: Column(
            children: [
              TextField(focusNode: editor, controller: controller),
              AnchoredPopup(
                controller: popup,
                builder: (context, show) => Button(
                  label: "Inbox",
                  strength: ButtonStrength.plain,
                  onPressed: show,
                ),
                popupBuilder: (context, close) => const SizedBox(
                  width: 300,
                  child: TextField(autofocus: true),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    editor.requestFocus();
    await tester.pump();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(find.text("Inbox")));
    await tester.pumpAndSettle();
    expect(editor.hasFocus, isTrue);
    expect(find.bySemanticsLabel("Dismiss popup"), findsNothing);
    final field = find.byType(TextField).last;
    final element = tester.element(field);
    await tester.enterText(find.byType(TextField).first, "still editing");
    await tester.tap(find.text("Inbox"));
    await tester.pumpAndSettle();
    expect(tester.element(field), same(element));
    expect(editor.hasFocus, isFalse);
    expect(find.bySemanticsLabel("Dismiss popup"), findsOneWidget);
    await tester.enterText(field, "persistent filter");
    expect(controller.text, "still editing");
    popup.close();
    await tester.pumpAndSettle();
    expect(editor.hasFocus, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets("hover crosses the popup gap and closes after leaving", (
    tester,
  ) async {
    final popup = AnchoredPopupController();
    addTearDown(popup.dispose);
    await tester.pumpPanel(
      const [],
      at: PanelLocation.component(
        Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: AnchoredPopup(
              controller: popup,
              offset: const Offset(0, 16),
              builder: (context, show) => Button(
                label: "Open",
                strength: ButtonStrength.plain,
                onPressed: show,
              ),
              popupBuilder: (context, close) => const SizedBox(
                width: 300,
                height: 200,
                child: Text("Preview"),
              ),
            ),
          ),
        ),
      ),
    );
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: const Offset(700, 500));
    await mouse.moveTo(tester.getCenter(find.text("Open")));
    await tester.pumpAndSettle();
    expect(popup.presentation, PopupPresentation.preview);
    final trigger = tester.getRect(find.byType(Button));
    await mouse.moveTo(Offset(trigger.center.dx, trigger.bottom + 8));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text("Preview"), findsOneWidget);
    await mouse.moveTo(tester.getCenter(find.text("Preview")));
    await tester.pump(const Duration(seconds: 1));
    expect(popup.presentation, PopupPresentation.preview);
    await mouse.moveTo(const Offset(700, 500));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    expect(popup.presentation, PopupPresentation.closed);
    expect(find.text("Preview"), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets("Escape dismisses hover without changing editor focus", (
    tester,
  ) async {
    var editorDismissals = 0;
    final editor = FocusNode(
      onKeyEvent: (_, event) {
        if (event is KeyDownEvent &&
            event.logicalKey == LogicalKeyboardKey.escape) {
          editorDismissals++;
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
    );
    addTearDown(editor.dispose);
    await tester.showComponent(
      Scaffold(
        body: Column(
          children: [
            TextField(focusNode: editor),
            AnchoredPopup(
              builder: (context, show) => Button(
                label: "Open",
                strength: ButtonStrength.plain,
                onPressed: show,
              ),
              popupBuilder: (context, close) => const Text("Preview"),
            ),
          ],
        ),
      ),
    );
    editor.requestFocus();
    await tester.pump();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(find.text("Open")));
    await tester.pumpAndSettle();
    expect(find.text("Preview"), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text("Preview"), findsNothing);
    expect(editor.hasFocus, isTrue);
    expect(editorDismissals, 0);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(editorDismissals, 1);
    await mouse.moveTo(const Offset(700, 500));
    await mouse.moveTo(tester.getCenter(find.text("Open")));
    await tester.pumpAndSettle();
    expect(find.text("Preview"), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets("the first preview click focuses before invoking its action", (
    tester,
  ) async {
    final popup = AnchoredPopupController();
    addTearDown(popup.dispose);
    PopupPresentation? invoked;
    await tester.pumpPanel(
      const [],
      at: PanelLocation.component(
        Scaffold(
          body: AnchoredPopup(
            controller: popup,
            builder: (context, show) => Button(
              label: "Inbox",
              strength: ButtonStrength.plain,
              onPressed: show,
            ),
            popupBuilder: (context, close) => Button(
              label: "Navigate to issue",
              strength: ButtonStrength.plain,
              onPressed: () => invoked = popup.presentation,
            ),
          ),
        ),
      ),
    );
    popup.preview();
    await tester.pumpAndSettle();
    await tester.tap(find.text("Navigate to issue"));
    await tester.pumpAndSettle();
    expect(invoked, PopupPresentation.focused);
    expect(tester.takeException(), isNull);
  });

  testWidgets("scope dismissal does not restore prior editor focus", (
    tester,
  ) async {
    final popup = AnchoredPopupController();
    final editor = FocusNode();
    addTearDown(popup.dispose);
    addTearDown(editor.dispose);
    await tester.showComponent(
      Scaffold(
        body: Column(
          children: [
            TextField(focusNode: editor),
            AnchoredPopup(
              controller: popup,
              builder: (context, show) => Button(
                label: "Inbox",
                strength: ButtonStrength.plain,
                onPressed: show,
              ),
              popupBuilder: (context, close) =>
                  const TextField(autofocus: true),
            ),
          ],
        ),
      ),
    );
    editor.requestFocus();
    await tester.pump();
    popup.openFocused();
    await tester.pumpAndSettle();
    popup.close(reason: PopupCloseReason.scopeChanged);
    await tester.pumpAndSettle();
    expect(editor.hasFocus, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets("removing an open anchor removes the popup and its history", (
    tester,
  ) async {
    final visible = ValueNotifier(true);
    addTearDown(visible.dispose);
    await tester.pumpPanel(
      const [],
      at: PanelLocation.component(
        Scaffold(
          body: ValueListenableBuilder(
            valueListenable: visible,
            builder: (context, value, _) => value
                ? AnchoredPopup(
                    builder: (context, show) => Button(
                      label: "Open",
                      strength: ButtonStrength.plain,
                      onPressed: show,
                    ),
                    popupBuilder: (context, close) => const Text("Popup"),
                  )
                : const Text("Removed"),
          ),
        ),
      ),
    );
    await tester.tap(find.text("Open"));
    await tester.pumpAndSettle();
    visible.value = false;

    await tester.pumpAndSettle();
    expect(find.text("Popup"), findsNothing);
    expect(find.text("Removed"), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets("selector selection closes the popup without popping the page", (
    tester,
  ) async {
    await tester.pumpPanel(
      const [],
      at: PanelLocation.component(
        Scaffold(
          body: SelectorPopup<String>(
            choices: const AsyncData(["Organization"]),
            face: (_) => const SelectorFace(
              label: "Choose organization",
              icon: Icon(Icons.book),
            ),
            contentBuilder: (items, selected, onSelect) => Button(
              label: items.single,
              strength: ButtonStrength.plain,
              onPressed: () => onSelect(items.single),
            ),
          ),
        ),
      ),
    );
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: const Offset(700, 500));
    await mouse.moveTo(tester.getCenter(find.text("Choose organization")));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel("Dismiss popup"), findsNothing);
    await tester.tap(find.text("Organization"));
    await tester.pumpAndSettle();
    expect(find.text("Organization"), findsNothing);

    expect(find.text("Choose organization"), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets("mobile selector opens a sheet only after activation", (
    tester,
  ) async {
    await tester.pumpPanel(
      [window(const Size(390, 844))],
      at: PanelLocation.component(
        Scaffold(
          body: SelectorPopup<String>(
            choices: const AsyncData(["Book"]),
            selected: const AsyncData("Book"),
            face: (_) => const SelectorFace(
              label: "Choose book",
              icon: Icon(Icons.book),
            ),
            contentBuilder: (items, selected, onSelect) => Button(
              label: items.single,
              strength: ButtonStrength.plain,
              onPressed: () => onSelect(items.single),
            ),
          ),
        ),
      ),
    );
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: const Offset(300, 500));
    await mouse.moveTo(tester.getCenter(find.text("Choose book")));
    await tester.pumpAndSettle();
    expect(find.text("Book"), findsNothing);
    await tester.tap(find.text("Choose book"));
    await tester.pumpAndSettle();
    expect(find.text("Book"), findsOneWidget);
    await tester.tap(find.text("Book"));
    await tester.pumpAndSettle();
    expect(find.text("Book"), findsNothing);
    expect(find.text("Choose book"), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets("a screen reader reaches an open popup's content and buttons", (
    tester,
  ) async {
    final panel = await tester.pumpPanel(
      const [],
      at: PanelLocation.component(
        Scaffold(
          body: Column(
            children: [
              const Text("Page behind"),
              AnchoredPopup(
                builder: (context, show) => Button(
                  label: "Inbox",
                  strength: ButtonStrength.plain,
                  onPressed: show,
                ),
                popupBuilder: (context, close) => SizedBox(
                  width: 300,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text("No changes waiting"),
                      Button(
                        label: "Close popup",
                        strength: ButtonStrength.plain,
                        onPressed: close,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    await panel.activateWithScreenReader("Inbox");

    expect(semanticsLabeled("No changes waiting"), hasLength(1));
    await panel.activateWithScreenReader("Close popup");
    expect(semanticsLabeled("No changes waiting"), isEmpty);
    expect(semanticsButton("Inbox").isTappable, isTrue);
  });

  testWidgets("a dialog opened from an open popup keeps the focus it takes", (
    tester,
  ) async {
    final panel = await tester.pumpPanel(
      const [],
      at: PanelLocation.component(
        Scaffold(
          body: AnchoredPopup(
            builder: (context, show) => Button(
              label: "Inbox",
              strength: ButtonStrength.plain,
              onPressed: show,
            ),
            popupBuilder: (context, close) => SizedBox(
              width: 300,
              child: Button(
                label: "Explain",
                strength: ButtonStrength.plain,
                onPressed: () => showAdvancedDialog<void>(
                  context: context,
                  builder: (context) => const AlertDialog(
                    content: TextField(
                      autofocus: true,
                      decoration: InputDecoration(labelText: "Reason"),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await panel.activateWithScreenReader("Inbox");

    await panel.activateWithScreenReader("Explain");

    expect(panel.field("Reason").isFocused, isTrue);
    await panel.field("Reason").edit("late");
    expect(panel.field("Reason").value, "late");
    expect(panel.field("Reason").isFocused, isTrue);
  });

  testWidgets("a preview leaves as soon as another one shows", (tester) async {
    Widget popup(String name) => AnchoredPopup(
      targetAnchor: Alignment.bottomLeft,
      popupAnchor: Alignment.topLeft,
      builder: (context, show) =>
          SizedBox(width: 120, height: 40, child: Text(name)),
      popupBuilder: (context, close) => Text("Inside $name"),
    );
    final panel = await tester.pumpPanel(
      const [],
      at: PanelLocation.component(
        Scaffold(body: Row(children: [popup("First"), popup("Second")])),
      ),
    );
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(find.text("First")));
    await panel.eventually(() => expect(panel.shows("Inside First"), isTrue));

    await mouse.moveTo(tester.getCenter(find.text("Second")));
    await panel.eventually(() => expect(panel.shows("Inside Second"), isTrue));

    expect(panel.shows("Inside First"), isFalse);
  });

  testWidgets("a popup takes the keyboard once what opens it stands there", (
    tester,
  ) async {
    final popup = AnchoredPopupController();
    addTearDown(popup.dispose);
    final hidden = ValueNotifier(true);
    addTearDown(hidden.dispose);
    final panel = await tester.pumpPanel(
      const [],
      at: PanelLocation.component(
        Scaffold(
          body: ValueListenableBuilder(
            valueListenable: hidden,
            builder: (context, hidden, child) =>
                ExcludeFocus(excluding: hidden, child: child!),
            child: AnchoredPopup(
              controller: popup,
              targetAnchor: Alignment.bottomLeft,
              popupAnchor: Alignment.topLeft,
              builder: (context, show) => const SizedBox(width: 40, height: 40),
              popupBuilder: (context, close) =>
                  const Focus(debugLabel: "Inside", child: Text("Inside")),
            ),
          ),
        ),
      ),
    );
    popup.openFocused();
    await tester.pump();
    hidden.value = false;
    await panel.settle();

    expect(FocusManager.instance.primaryFocus?.debugLabel, "Inside");
  });

  testWidgets("the keyboard goes to what asks for it in a popup, not to what "
      "comes first", (tester) async {
    final popup = AnchoredPopupController();
    addTearDown(popup.dispose);
    final panel = await tester.pumpPanel(
      const [],
      at: PanelLocation.component(
        Scaffold(
          body: AnchoredPopup(
            controller: popup,
            targetAnchor: Alignment.bottomLeft,
            popupAnchor: Alignment.topLeft,
            builder: (context, show) => const Text("Target"),
            popupBuilder: (context, close) => const Column(
              children: [
                Focus(debugLabel: "First", child: Text("First")),
                Focus(debugLabel: "Asks", autofocus: true, child: Text("Asks")),
              ],
            ),
          ),
        ),
      ),
    );

    popup.openFocused();
    await panel.settle();

    expect(FocusManager.instance.primaryFocus?.debugLabel, "Asks");
  });

  testWidgets("a pane shows no ring while the keyboard is in a popup of it", (
    tester,
  ) async {
    final popup = AnchoredPopupController();
    addTearDown(popup.dispose);
    final panel = await tester.pumpPanel(
      const [],
      at: PanelLocation.component(
        Scaffold(
          body: Pane(
            id: "bar",
            child: AnchoredPopup(
              controller: popup,
              targetAnchor: Alignment.bottomLeft,
              popupAnchor: Alignment.topLeft,
              builder: (context, show) =>
                  Button(label: "Open", onPressed: show),
              popupBuilder: (context, close) =>
                  Button(label: "Inside", onPressed: close),
            ),
          ),
        ),
      ),
    );
    FocusType ring() => tester
        .widget<FocusHighlight>(
          find
              .ancestor(
                of: find.byType(AnchoredPopup),
                matching: find.byType(FocusHighlight),
              )
              .first,
        )
        .type;
    await panel.press(LogicalKeyboardKey.tab);
    expect(ring(), isNot(FocusType.none));

    popup.openFocused();
    await panel.settle();
    expect(ring(), FocusType.none);

    popup.close();
    await panel.settle();
    expect(ring(), isNot(FocusType.none));
  });
}

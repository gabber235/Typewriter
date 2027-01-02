import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  testWidgets(
    "an action in the row shows progress until it finishes and runs once",
    (tester) async {
      final finish = Completer<void>();
      var runs = 0;
      final panel = await tester.pumpPanel(
        const [],
        at: PanelLocation.component(
          ActionSurface([
            numberedAction(
              0,
              onInvoke: (_) {
                runs++;
                return finish.future;
              },
            ),
          ]),
        ),
      );

      await tester.tap(find.text("Action 0"));
      await tester.pump(const Duration(milliseconds: 150));

      expect(find.bySemanticsLabel("Action 0, in progress"), findsOneWidget);

      await tester.tap(find.bySemanticsLabel("Action 0, in progress"));
      await tester.pump();
      finish.complete();
      await panel.settle();

      expect(find.bySemanticsLabel("Action 0, in progress"), findsNothing);
      expect(runs, 1);
    },
  );

  testWidgets("an action in the row is heard as a button the user can tap", (
    tester,
  ) async {
    await tester.pumpPanel(
      const [],
      at: PanelLocation.component(
        ActionSurface([numberedAction(0, onInvoke: (_) {})]),
      ),
    );

    // The chip also reads out its shortcut key after its label.
    final chip = find.semantics
        .byPredicate(
          (node) => node.isButton && node.spoken.startsWith("Action 0"),
        )
        .evaluate()
        .single;

    expect(chip.isTappable, isTrue);
  });

  group("the row", () {
    ActionShortcut offers(Command command, String label, {int priority = 0}) =>
        ActionShortcut(
          command: command,
          label: label,
          priority: priority,
          onInvoke: (_) {},
        );

    /// A page around a focused item, each with its actions.
    Future<void> show(
      WidgetTester tester, {
      double width = 1000,
      bool motion = false,
    }) => tester.pumpPanel(
      const [],
      motion: motion,
      at: PanelLocation.component(
        ManagedActionSet(
          shortcuts: [
            offers(GeneralCommands.search, "Search", priority: -12),
            offers(GeneralCommands.showShortcuts, "All", priority: -11),
            offers(ItemCommands.create, "New book", priority: 100),
            offers(ItemCommands.copy, "Copy selection", priority: 100),
            offers(BoardCommands.moveItems, "Move", priority: 100),
          ],
          child: ActionSurface([
            offers(ItemCommands.delete, "Details"),
          ], rowWidth: width),
        ),
      ),
    );

    testWidgets("puts what is closest to the user furthest to the right", (
      tester,
    ) async {
      await show(tester);

      final places = [
        for (final label in ["Search", "New book", "Copy selection", "Details"])
          tester.getRect(find.text(label)).left,
      ];
      expect(places, [...places]..sort());
      final row = tester.getRect(find.byType(ActionRow));
      expect(places.first - row.left, lessThan(80));
      // The key of the last action closes the row.
      expect(row.right - tester.getRect(find.text("Del")).right, lessThan(80));
    });

    testWidgets("leaves out the furthest first, but never the way to all", (
      tester,
    ) async {
      await show(tester, width: 400);

      expect(find.text("All").hitTestable(), findsOneWidget);

      expect(find.text("Search").hitTestable(), findsNothing);
      expect(find.text("New book").hitTestable(), findsNothing);
      expect(find.text("Details").hitTestable(), findsOneWidget);
    });

    testWidgets("keeps back what another mode offers", (tester) async {
      await show(tester);

      expect(find.text("Move"), findsNothing);
    });

    testWidgets("steps back until the pointer comes, each way from the left", (
      tester,
    ) async {
      await show(tester, motion: true);
      await tester.pumpAndSettle();
      final back = _strengths(tester);
      expect(back.toSet(), hasLength(1));
      expect(back.first, lessThan(1));
      expect(_faded(tester, back.first), hasLength(back.length));

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(tester.getCenter(find.byType(ActionRow)));
      await _frames(tester, 12);
      final coming = _strengths(tester);
      expect(coming, [...coming]..sort((a, b) => b.compareTo(a)));
      expect(coming.first, greaterThan(coming.last));
      await tester.pumpAndSettle();
      expect(_strengths(tester).toSet(), {1});
      expect(_faded(tester, back.first), isEmpty);

      await mouse.moveTo(Offset.zero);
      await _frames(tester, 12);
      final going = _strengths(tester);
      expect(going, [...going]..sort());
      expect(going.first, lessThan(going.last));
      await tester.pumpAndSettle();
      expect(_strengths(tester), back);
    });

    testWidgets("goes on to the right when the pointer only passes", (
      tester,
    ) async {
      await show(tester, motion: true);
      await tester.pumpAndSettle();
      final back = _strengths(tester);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: Offset.zero);

      await mouse.moveTo(tester.getCenter(find.byType(ActionRow)));
      await _frames(tester, 8);
      await mouse.moveTo(Offset.zero);
      final last = <double>[];
      for (var frame = 0; frame < 30; frame++) {
        await _frames(tester, 1);
        last.add(_strengths(tester).last);
      }
      expect(last.max, greaterThan(back.last), reason: "it still comes by");
      await tester.pumpAndSettle();
      expect(_strengths(tester), back);
    });

    testWidgets("comes forward while the keyboard is in it", (tester) async {
      await show(tester);
      final back = _strengths(tester);
      expect(back.first, lessThan(1));

      final elsewhere = primaryFocus!;
      Focus.of(tester.element(find.text("New book"))).requestFocus();
      await tester.pumpAndSettle();
      expect(_strengths(tester).toSet(), {1});

      elsewhere.requestFocus();
      await tester.pumpAndSettle();
      expect(_strengths(tester), back);
    });

    testWidgets("never steps back for who needs high contrast", (tester) async {
      await show(tester);
      expect(_strengths(tester).first, lessThan(1));

      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(
            disableAnimations: true,
            highContrast: true,
          );
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await tester.pumpAndSettle();
      expect(_strengths(tester).toSet(), {1});
    });
  });

  group("keys that must be held", () {
    const hold = ButtonHold.heavy("You can undo this.", about: "HELLO");
    final runs = <String>[];
    setUp(runs.clear);

    ActionShortcut delete({ButtonHold? as, bool show = true}) => ActionShortcut(
      command: ItemCommands.delete,
      label: "Delete",
      priority: 1,
      hold: as ?? hold,
      show: show,
      onInvoke: (_) => runs.add("delete"),
    );

    Future<PanelDriver> show(
      WidgetTester tester,
      List<ActionShortcut> actions, {
      double? rowWidth,
    }) => tester.pumpPanel(
      const [],
      at: PanelLocation.component(ActionSurface(actions, rowWidth: rowWidth)),
    );

    Future<void> wait(WidgetTester tester, int milliseconds) async {
      for (var spent = 0; spent < milliseconds; spent += 16) {
        await tester.pump(const Duration(milliseconds: 16));
      }
    }

    testWidgets("run the action once they were down long enough", (
      tester,
    ) async {
      await show(tester, [delete()]);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.delete);
      await wait(tester, 800);
      expect(runs, isEmpty);
      expect(find.text("Hold to delete HELLO"), findsOneWidget);
      expect(find.text("You can undo this."), findsOneWidget);
      expect(_strengths(tester).toSet(), {1});
      await wait(tester, 800);
      expect(runs, ["delete"]);

      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.delete);
      await wait(tester, 1600);
      expect(runs, hasLength(1), reason: "until the key was let go");
      await tester.sendKeyUpEvent(LogicalKeyboardKey.delete);
      await tester.pumpAndSettle();
      expect(find.text("Hold to delete HELLO"), findsNothing);
    });

    testWidgets("say to go on when they came up too soon", (tester) async {
      await show(tester, [delete()]);

      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      await wait(tester, 300);
      expect(find.text("Keep holding to delete HELLO"), findsOneWidget);
      await wait(tester, 2500);
      expect(find.text("Keep holding to delete HELLO"), findsNothing);
      expect(runs, isEmpty);
    });

    testWidgets("show their action also where the row leaves it out", (
      tester,
    ) async {
      await show(tester, [delete(show: false)], rowWidth: 200);
      expect(find.text("Delete"), findsNothing);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.delete);
      await wait(tester, 300);
      expect(find.text("Delete"), findsOneWidget);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.delete);
      await wait(tester, 3000);
      expect(find.text("Delete"), findsNothing);
    });

    testWidgets("let go when the action is about something else", (
      tester,
    ) async {
      final shown = ValueNotifier(hold);
      addTearDown(shown.dispose);
      await tester.pumpPanel(
        const [],
        at: PanelLocation.component(
          ValueListenableBuilder(
            valueListenable: shown,
            builder: (context, hold, _) => ActionSurface([delete(as: hold)]),
          ),
        ),
      );

      await tester.sendKeyDownEvent(LogicalKeyboardKey.delete);
      await wait(tester, 600);
      shown.value = const ButtonHold.heavy(
        "You can undo this.",
        about: "GOODBYE",
      );
      await wait(tester, 2000);
      expect(runs, isEmpty);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.delete);
      await tester.pumpAndSettle();
    });

    testWidgets("end when their action goes away", (tester) async {
      final there = ValueNotifier(true);
      addTearDown(there.dispose);
      await tester.pumpPanel(
        const [],
        at: PanelLocation.component(
          ValueListenableBuilder(
            valueListenable: there,
            builder: (context, there, _) =>
                there ? ActionSurface([delete()]) : const ActionRow(),
          ),
        ),
      );

      await tester.sendKeyDownEvent(LogicalKeyboardKey.delete);
      await wait(tester, 600);
      there.value = false;
      await wait(tester, 2000);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.delete);
      await tester.pumpAndSettle();
      expect(runs, isEmpty);
      expect(find.text("Delete"), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets("are not needed for a pointer, which holds the row itself", (
      tester,
    ) async {
      await show(tester, [delete()]);

      await tester.tap(find.text("Delete"));
      await wait(tester, 300);
      expect(runs, isEmpty);
      await tester.hold(find.text("Delete"));

      expect(runs, ["delete"]);
      await tester.pumpAndSettle();
    });

    testWidgets("press a button that asks for the hold itself, which a pointer "
        "in the row already gave", (tester) async {
      await show(tester, [
        ActionShortcut(
          command: ItemCommands.delete,
          label: "Delete",
          priority: 1,
          hold: hold,
          onInvoke: (_) => runs.add("press"),
          onHeld: (_) => runs.add("delete"),
        ),
      ]);

      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      expect(runs, ["press"]);
      await tester.hold(find.text("Delete"));

      expect(runs, ["press", "delete"]);
      await tester.pumpAndSettle();
    });

    testWidgets("are not needed for a screen reader either", (tester) async {
      await show(tester, [delete()]);
      final chip = find.semantics.byPredicate(
        (node) => node.isButton && node.spoken.startsWith("Delete"),
      );
      expect(
        chip.evaluate().single.getSemanticsData().hint,
        "Hold to delete HELLO. You can undo this.",
      );

      tester.semantics.tap(chip);
      await tester.pumpAndSettle();
      expect(runs, ["delete"]);
    });
  });
}

Future<void> _frames(WidgetTester tester, int count) async {
  for (var frame = 0; frame < count; frame++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

/// What is drawn at [strength].
Iterable<OpacityLayer> _faded(WidgetTester tester, double strength) => tester
    .layers
    .whereType<OpacityLayer>()
    .where((layer) => layer.alpha == Color.getAlphaFromOpacity(strength));

/// How strongly each action of the row is drawn, from left to right.
List<double> _strengths(WidgetTester tester) => tester
    .renderObject(
      find.byWidgetPredicate((it) => "${it.runtimeType}" == "_ActionRowLayout"),
    )
    .toDiagnosticsNode()
    .getProperties()
    .whereType<IterableProperty<double>>()
    .singleWhere((it) => it.name == "strengths")
    .value!
    .toList();

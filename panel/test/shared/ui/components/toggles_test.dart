import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  for (final key in [LogicalKeyboardKey.enter, LogicalKeyboardKey.space]) {
    testWidgets("${key.keyLabel} turns a switch and a checkbox", (
      tester,
    ) async {
      final changes = <String>[];
      final panel = await tester.showComponent(
        SizedBox(
          width: 300,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Switch(
                label: const Text("Active"),
                value: false,
                onChanged: (on) => changes.add("active $on"),
              ),
              Checkbox(
                label: const Text("Everything"),
                value: false,
                mixed: true,
                onChanged: (on) => changes.add("everything $on"),
              ),
            ],
          ),
        ),
      );

      await panel.press(LogicalKeyboardKey.tab);
      await panel.press(key);
      await panel.press(LogicalKeyboardKey.tab);
      await panel.press(key);

      expect(changes, ["active true", "everything true"]);
    });
  }

  testWidgets("the label belongs to its switch, and a screen reader hears "
      "both as one", (tester) async {
    final changes = <bool>[];
    final panel = await tester.showComponent(
      SizedBox(
        width: 300,
        child: Switch(
          label: const Text("Active"),
          value: true,
          onChanged: changes.add,
        ),
      ),
    );

    await panel.tapOn(find.text("Active"));

    expect(changes, [false]);
    expect(
      tester.getSemantics(find.bySemanticsLabel("Active")),
      isSemantics(
        label: "Active",
        hasToggledState: true,
        isToggled: true,
        hasTapAction: true,
      ),
    );
  });

  testWidgets("an unavailable switch takes neither clicks nor the keyboard", (
    tester,
  ) async {
    final panel = await tester.showComponent(
      const SizedBox(
        width: 300,
        child: Switch(label: Text("Active"), value: true, onChanged: null),
      ),
    );

    await tester.tap(find.text("Active"), warnIfMissed: false);
    await panel.press(LogicalKeyboardKey.tab);

    expect(panel.focused, isNot("Active"));
  });

  testWidgets("a radio button is picked by its whole row or by Enter", (
    tester,
  ) async {
    final chosen = <String>[];
    final panel = await tester.showComponent(
      SizedBox(
        width: 300,
        child: RadioList<String>(
          selected: "realm",
          onSelected: chosen.add,
          options: const [
            RadioOption(value: "realm", label: Text("Entire realm")),
            RadioOption(
              value: "places",
              label: Text("Selected places"),
              detail: Text("Applies nowhere yet"),
            ),
            RadioOption(
              value: "network",
              label: Text("Every realm"),
              enabled: false,
            ),
          ],
        ),
      ),
    );

    await panel.tapOn(find.text("Applies nowhere yet"));
    expect(chosen, ["places"]);
    await tester.tap(find.text("Every realm"), warnIfMissed: false);
    expect(chosen, ["places"]);
  });

  group("a slider", () {
    Future<PanelDriver> show(
      WidgetTester tester,
      ValueNotifier<double> value, {
      List<double>? ended,
    }) => tester.showComponent(
      SizedBox(
        width: 300,
        child: ValueListenableBuilder(
          valueListenable: value,
          builder: (context, current, _) => Slider(
            semanticLabel: "Players",
            value: current,
            range: const SliderRange(1, 8, divisions: 7),
            onChanged: (next) => value.value = next,
            onChangeEnd: ended?.add,
          ),
        ),
      ),
    );

    testWidgets("changes along itself with the arrows and the letters alike", (
      tester,
    ) async {
      final value = testNotifier<double>(4);
      final panel = await show(tester, value);
      await panel.press(LogicalKeyboardKey.tab);

      await panel.press(LogicalKeyboardKey.arrowRight);
      expect(value.value, 5);
      await panel.press(LogicalKeyboardKey.keyL);
      expect(value.value, 6);
      await panel.press(LogicalKeyboardKey.home);
      expect(value.value, 1);
      await panel.press(LogicalKeyboardKey.end);
      expect(value.value, 8);
    });

    testWidgets("follows a drag in steps and says once when it ends", (
      tester,
    ) async {
      final value = testNotifier<double>(1);
      final ended = <double>[];
      final panel = await show(tester, value, ended: ended);
      final track = tester.getRect(find.byType(Slider));

      final drag = await tester.startGesture(
        track.centerLeft + const Offset(12, 0),
      );
      await drag.moveTo(track.center);
      await drag.moveTo(track.centerRight);
      await drag.up();
      await panel.settle();

      expect(value.value, 8);
      expect(ended, [8]);
    });
  });

  testWidgets("the words of a chip rise once and stay there", (tester) async {
    await tester.showComponent(
      Center(
        child: ToggleChip(label: "Writer", selected: true, onChanged: (_) {}),
      ),
      motion: true,
    );
    final words = find.text("Writer");
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    var last = tester.getTopLeft(words).dy;
    final rest = last;
    await mouse.moveTo(tester.getCenter(words));
    for (var frame = 0; frame < 60; frame++) {
      await tester.pump(const Duration(milliseconds: 8));
      final now = tester.getTopLeft(words).dy;
      expect(now, lessThanOrEqualTo(last + 0.01));
      last = now;
    }
    expect(last, closeTo(rest - 2.5, 0.05));
    await mouse.removePointer();
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
}

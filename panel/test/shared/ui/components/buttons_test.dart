import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

const _button = ValueKey("button");
const _icon = Icon(Icons.add);

void _press() {}

typedef _Make = Widget Function(Widget label, {ButtonStyle? style});

final _filledLike = <String, (_Make plain, _Make withIcon)>{
  "ElevatedButton": (
    (label, {style}) => ElevatedButton(
      key: _button,
      onPressed: _press,
      style: style,
      child: label,
    ),
    (label, {style}) => ElevatedButton.icon(
      key: _button,
      onPressed: _press,
      style: style,
      icon: _icon,
      label: label,
    ),
  ),
  "FilledButton": (
    (label, {style}) => FilledButton(
      key: _button,
      onPressed: _press,
      style: style,
      child: label,
    ),
    (label, {style}) => FilledButton.icon(
      key: _button,
      onPressed: _press,
      style: style,
      icon: _icon,
      label: label,
    ),
  ),
  "FilledButton.tonal": (
    (label, {style}) => FilledButton.tonal(
      key: _button,
      onPressed: _press,
      style: style,
      child: label,
    ),
    (label, {style}) => FilledButton.tonalIcon(
      key: _button,
      onPressed: _press,
      style: style,
      icon: _icon,
      label: label,
    ),
  ),
  "OutlinedButton": (
    (label, {style}) => OutlinedButton(
      key: _button,
      onPressed: _press,
      style: style,
      child: label,
    ),
    (label, {style}) => OutlinedButton.icon(
      key: _button,
      onPressed: _press,
      style: style,
      icon: _icon,
      label: label,
    ),
  ),
  for (final variant in [LoadingVariant.filled, LoadingVariant.outlined])
    "LoadingButton.${variant.name}": _loading(variant),
};

final _text = <String, (_Make plain, _Make withIcon)>{
  "TextButton": (
    (label, {style}) =>
        TextButton(key: _button, onPressed: _press, style: style, child: label),
    (label, {style}) => TextButton.icon(
      key: _button,
      onPressed: _press,
      style: style,
      icon: _icon,
      label: label,
    ),
  ),
  "LoadingButton.text": _loading(LoadingVariant.text),
};

(_Make, _Make) _loading(LoadingVariant variant) => (
  (label, {style}) => LoadingButton(
    key: _button,
    variant: variant,
    onPressed: _press,
    style: style,
    child: label,
  ),
  (label, {style}) => LoadingButton.icon(
    key: _button,
    variant: variant,
    onPressed: _press,
    style: style,
    icon: _icon,
    label: label,
  ),
);

extension on WidgetTester {
  Future<PanelDriver> showScaled(double scale, Widget child) => showComponent(
    MediaQuery(
      data: MediaQueryData(textScaler: TextScaler.linear(scale)),
      child: child,
    ),
  );

  Rect get surface => getRect(
    find
        .descendant(of: find.byKey(_button), matching: find.byType(Material))
        .first,
  );

  (double, double) sidesOf(Finder first, Finder last) =>
      (getRect(first).left - surface.left, surface.right - getRect(last).right);
}

void main() {
  const label = Text("Go on");
  final labelFinder = find.text("Go on");
  final iconFinder = find.byIcon(Icons.add);

  void sizes(
    Map<String, (_Make, _Make)> buttons,
    Map<
      double,
      ({
        double height,
        double icon,
        (double, double) plain,
        (double, double) withIcon,
      })
    >
    expected,
  ) {
    for (final MapEntry(key: name, value: (plain, withIcon))
        in buttons.entries) {
      testWidgets("$name grows with its text", (tester) async {
        for (final MapEntry(key: scale, value: size) in expected.entries) {
          await tester.showScaled(scale, plain(label));
          expect(tester.surface.height, size.height, reason: "at $scale");
          expect(
            tester.sidesOf(labelFinder, labelFinder),
            size.plain,
            reason: "at $scale",
          );

          await tester.showScaled(scale, withIcon(label));
          expect(tester.surface.height, size.height, reason: "at $scale");
          expect(
            tester.getSize(iconFinder),
            Size.square(size.icon),
            reason: "at $scale",
          );
          expect(
            tester.sidesOf(iconFinder, labelFinder),
            size.withIcon,
            reason: "at $scale",
          );
        }
      });
    }
  }

  sizes(_filledLike, {
    1: (height: 40, icon: 18, plain: (24, 24), withIcon: (16, 24)),
    1.25: (height: 40, icon: 20.5, plain: (21, 21), withIcon: (14, 21)),
    2: (height: 50, icon: 28, plain: (18, 18), withIcon: (12, 18)),
    3: (height: 67, icon: 28, plain: (18, 18), withIcon: (12, 18)),
  });
  sizes(_text, {
    1: (height: 40, icon: 18, plain: (12, 12), withIcon: (12, 16)),
    2: (height: 50, icon: 28, plain: (8, 8), withIcon: (4, 4)),
  });

  for (final MapEntry(key: name, value: (plain, _)) in {
    ..._filledLike,
    ..._text,
  }.entries) {
    testWidgets("$name keeps room around a wrapped label", (tester) async {
      await tester.showScaled(
        1,
        SizedBox(width: 120, child: plain(const Text("Several words here"))),
      );

      final lines = tester.getRect(find.text("Several words here"));
      expect(lines.height, greaterThan(40));
      expect(tester.surface.height, lines.height + 16);
    });

    testWidgets("$name lets a local style decide", (tester) async {
      await tester.showScaled(
        2,
        plain(
          const Row(mainAxisSize: MainAxisSize.min, children: [_icon, label]),
          style: const ButtonStyle(
            padding: WidgetStatePropertyAll(
              EdgeInsets.symmetric(horizontal: 5),
            ),
            minimumSize: WidgetStatePropertyAll(Size.zero),
            iconSize: WidgetStatePropertyAll(16),
          ),
        ),
      );

      expect(tester.getSize(iconFinder), const Size.square(16));
      expect(tester.sidesOf(iconFinder, labelFinder), (5, 5));
      expect(tester.surface.height, tester.getSize(labelFinder).height);
    });
  }

  testWidgets(
    "desktop buttons have the same room for labels as mobile buttons",
    (tester) async {
      for (final (scale, height) in [(1.0, 40.0), (2.0, 50.0)]) {
        await tester.showScaled(
          scale,
          FilledButton(key: _button, onPressed: _press, child: label),
        );
        expect(tester.surface.height, height);
      }
    },
    variant: TargetPlatformVariant.only(TargetPlatform.macOS),
  );

  testWidgets("compact density keeps its height and still leaves room", (
    tester,
  ) async {
    for (final MapEntry(key: name, value: (plain, withIcon)) in {
      ..._filledLike,
      ..._text,
    }.entries) {
      const style = ButtonStyle(visualDensity: VisualDensity.compact);
      for (final make in [plain, withIcon]) {
        await tester.showScaled(1, make(label, style: style));
        expect(tester.surface.height, 32, reason: name);

        await tester.showScaled(2, make(label, style: style));
        expect(
          tester.surface.height,
          tester.getSize(labelFinder).height + 14,
          reason: name,
        );
      }
    }
  });

  testWidgets("a compact button theme overrides the panel default", (
    tester,
  ) async {
    await tester.showScaled(
      1,
      Builder(
        builder: (context) => FilledButtonTheme(
          data: FilledButtonThemeData(
            style: Theme.of(context).filledButtonTheme.style!
                .copyWith(visualDensity: VisualDensity.compact),
          ),
          child: FilledButton(key: _button, onPressed: _press, child: label),
        ),
      ),
    );
    expect(tester.surface.height, 32);
  });

  for (final variant in LoadingVariant.values) {
    testWidgets("the ${variant.name} spinner is as large as the text", (
      tester,
    ) async {
      for (final MapEntry(key: scale, value: size) in {
        1.0: 14.0,
        2.0: 28.0,
        // No larger than the icon it replaces.
        3.0: 28.0,
      }.entries) {
        for (final shape in LoadingButtonShape.values) {
          final completer = Completer<void>();
          final panel = await tester.showScaled(
            scale,
            KeyedSubtree(
              key: ValueKey((scale, shape)),
              child: shape.button(
                variant: variant,
                label: "Go",
                onPressed: () => completer.future,
              ),
            ),
          );
          await tester.tap(find.text("Go"));
          final spinner = find.byType(CircularProgressIndicator);
          await panel.eventually(() => expect(spinner, findsOneWidget));
          expect(
            tester.getSize(spinner),
            Size.square(size),
            reason: "${shape.name} at $scale",
          );
          completer.complete();
          await panel.eventually(() => expect(panel.says("Loading"), isFalse));
        }
      }
    });
  }

  testWidgets("an icon only button keeps its size", (tester) async {
    for (final scale in [1.0, 2.0]) {
      await tester.showScaled(
        scale,
        const IconButton(onPressed: _press, icon: _icon),
      );
      expect(tester.getSize(iconFinder), const Size.square(18));
    }
  });
}

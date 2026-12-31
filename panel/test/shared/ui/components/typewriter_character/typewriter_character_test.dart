import "dart:io";

import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

const _size = Size(350, 320);

void main() {
  /// Shows the character with [doing], and lets its file arrive.
  Future<ValueNotifier<TypewriterAct>> show(
    WidgetTester tester, {
    TypewriterAct doing = TypewriterAct.idle,
    Widget Function(Widget character)? around,
  }) async {
    final act = ValueNotifier(doing);
    addTearDown(act.dispose);
    final character = ValueListenableBuilder(
      valueListenable: act,
      builder: (context, doing, _) => TypewriterCharacter(doing: doing),
    );
    await tester.pumpPanel(
      const [livelyCharacter],
      at: PanelLocation.component(
        SizedBox.fromSize(
          size: _size,
          child: around?.call(character) ?? character,
        ),
      ),
      settle: false,
      motion: true,
    );
    await tester.eventually(() => expect(_drawing, findsOneWidget));
    for (var frame = 0; frame < 60; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    return act;
  }

  test("nothing it shows is still visible when the next part begins", () {
    final file = jsonDecode(
      File("assets/typewriter_character.json").readAsStringSync(),
    ) as Map<String, Object?>;
    final parts = {
      for (final marker in (file["markers"]! as List).cast<Map>())
        marker["cm"]: (
          from: marker["tm"] as num,
          to: (marker["tm"] as num) + (marker["dr"] as num),
        ),
    };
    num strength(List<Map> keys, num frame) =>
        ((keys.lastWhere((key) => key["t"] as num <= frame)["s"]) as List).first
            as num;
    final jumps = [
      for (final (part, rest) in [
        for (final TypewriterAct(:name) in TypewriterAct.values)
          if (parts.containsKey(name))
            (name, parts.containsKey("$name on") ? "$name on" : "idle on"),
      ])
        for (final layer in (file["layers"]! as List).cast<Map>())
          if ((layer["ks"] as Map)["o"] case {"a": 1, "k": final List keys})
            if (strength(keys.cast(), parts[part]!.to - 1) !=
                strength(keys.cast(), parts[rest]!.from))
              "${layer["nm"]} from $part to $rest",
    ];
    expect(jumps, isEmpty);
  });

  testWidgets("its place is there before the file is", (tester) async {
    await tester.pumpPanel(
      const [],
      at: PanelLocation.component(
        SizedBox.fromSize(size: _size, child: const TypewriterCharacter()),
      ),
    );

    expect(_drawing, findsNothing);
    expect(tester.getSize(find.byType(AspectRatio)), _size);
  });

  testWidgets("the drawing fills its place", (tester) async {
    await show(tester, around: (character) => Center(child: character));
    final container = ProviderScope.containerOf(tester.element(_drawing));
    final drawn = container.read(characterFileProvider).requireValue.bounds;
    expect(
      tester.getSize(_drawing).aspectRatio,
      moreOrLessEquals(drawn.width / drawn.height, epsilon: 0.01),
    );
  });

  testWidgets("it shows another act, a press and the pointer", (tester) async {
    final act = await show(tester);
    // Without anything new it breathes, which moves only little.
    Future<double> after(FutureOr<void> Function() change) async {
      final before = await _look(tester);
      await change();
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      return _difference(before, await _look(tester));
    }

    final breath = await after(() {});
    expect(await after(() => tester.tap(_drawing)), greaterThan(breath * 2));
    await tester.pump(const Duration(seconds: 1));

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: tester.getCenter(_drawing));
    // The far corner of the window, well outside the character.
    expect(
      await after(() => mouse.moveTo(Offset.zero)),
      greaterThan(breath * 2),
    );

    expect(
      await after(() => act.value = TypewriterAct.loading),
      greaterThan(breath * 2),
    );
  });

  testWidgets("another page comes up once the one before is down", (
    tester,
  ) async {
    const first = SizedBox(key: ValueKey("first"), height: 100);
    const second = SizedBox(key: ValueKey("second"), height: 100);
    final page = ValueNotifier<Widget?>(first);
    addTearDown(page.dispose);
    await show(
      tester,
      around: (_) => ValueListenableBuilder(
        valueListenable: page,
        builder: (context, page, _) => TypewriterCharacter(page: page),
      ),
    );
    final up = tester.getTopLeft(find.byWidget(first)).dy;

    page.value = second;
    var down = up;
    for (var frame = 0; find.byWidget(first).evaluate().isNotEmpty; frame++) {
      expect(frame, lessThan(60), reason: "the first one leaves");
      expect(find.byWidget(second), findsNothing);
      down = tester.getTopLeft(find.byWidget(first)).dy;
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(down, greaterThan(up + 50));

    expect(tester.getTopLeft(find.byWidget(second)).dy, greaterThan(up + 50));
    await tester.pump(const Duration(milliseconds: 600));
    expect(tester.getTopLeft(find.byWidget(second)).dy, closeTo(up, 5));
  });

  testWidgets("with reduced motion it holds a pose for each act", (
    tester,
  ) async {
    final act = await show(
      tester,
      around: (character) => ReducedMotion(child: character),
    );
    final poses = <Uint8List>[];
    for (final next in TypewriterAct.values) {
      act.value = next;
      await tester.pump();
      final pose = await _look(tester);
      expect(tester.binding.transientCallbackCount, 0, reason: next.name);

      await tester.tap(_drawing);
      await tester.pump(const Duration(milliseconds: 200));
      expect(_difference(pose, await _look(tester)), 0, reason: next.name);
      for (final other in poses) {
        expect(_difference(pose, other), isNot(0), reason: next.name);
      }
      poses.add(pose);
    }
  });

  testWidgets("its clock runs only while somebody can see it", (tester) async {
    final onStage = ValueNotifier(true);
    addTearDown(onStage.dispose);
    await show(
      tester,
      around: (character) => ValueListenableBuilder(
        valueListenable: onStage,
        child: character,
        builder: (context, onStage, child) =>
            TickerMode(enabled: onStage, child: child!),
      ),
    );
    expect(tester.binding.transientCallbackCount, isPositive);

    onStage.value = false;
    await tester.pump();
    await tester.pump();
    expect(tester.binding.transientCallbackCount, 0);

    onStage.value = true;
    await tester.pump();
    expect(tester.binding.transientCallbackCount, isPositive);

    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets("a screen reader skips it", (tester) async {
    final semantics = tester.ensureSemantics();
    await show(tester);
    expect(find.semantics.byAction(SemanticsAction.tap).evaluate(), isEmpty);
    semantics.dispose();
  });
}

final _drawing = find.descendant(
  of: find.byType(TypewriterCharacter),
  matching: find.byType(CharacterView),
);

Future<Uint8List> _look(WidgetTester tester) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.ancestor(of: _drawing, matching: find.byType(RepaintBoundary)).first,
  );
  return (await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 0.5);
    final bytes = await image.toByteData();
    image.dispose();
    return bytes!.buffer.asUint8List();
  }))!;
}

/// How far two pictures are apart on average, from 0 to 255.
double _difference(Uint8List a, Uint8List b) {
  var sum = 0;
  for (var i = 0; i < a.length; i++) {
    sum += (a[i] - b[i]).abs();
  }
  return sum / a.length;
}

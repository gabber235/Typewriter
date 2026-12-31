import "dart:ui" as ui;

import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

const _frame = Duration(milliseconds: 16);
const _picture = ValueKey("picture");

enum _State { loading, content, empty, failed }

void main() {
  const loading = Shimmer(
    label: "names",
    child: Align(alignment: Alignment.topLeft, child: Text("Somebody")),
  );

  /// A place of 700 by 600 that shows what the returned state says.
  Future<ValueNotifier<_State>> show(
    WidgetTester tester, {
    required Widget content,
    _State first = _State.loading,
    Widget cover = loading,
    bool keepsContent = false,
    bool reduced = false,
    bool loose = false,
  }) async {
    final state = ValueNotifier(first);
    addTearDown(state.dispose);
    final place = ValueListenableBuilder(
      valueListenable: state,
      builder: (context, state, _) => StateSwitch(
        content: keepsContent || state == _State.content ? content : null,
        cover: switch (state) {
          _State.loading => cover,
          _State.content => null,
          _State.empty => const StandIn(title: "No names"),
          _State.failed => const ErrorScreen(title: "Names did not load"),
        },
      ),
    );
    await tester.pumpPanel(
      const [livelyCharacter],
      at: PanelLocation.component(
        RepaintBoundary(
          key: _picture,
          child: Container(
            width: 700,
            height: 600,
            // A cover may then be smaller than the one before it.
            alignment: loose ? Alignment.topLeft : null,
            child: reduced ? ReducedMotion(child: place) : place,
          ),
        ),
      ),
      settle: false,
      motion: !reduced,
    );
    await tester.run(const Duration(seconds: 2));
    return state;
  }

  testWidgets("content stands in its place at once and can be used", (
    tester,
  ) async {
    var presses = 0;
    final state = await show(
      tester,
      content: Align(
        alignment: Alignment.bottomRight,
        child: Button(label: "Save", onPressed: () => presses++),
      ),
    );

    state.value = _State.content;
    await tester.pump();
    await tester.pump(_frame);
    final place = tester.getRect(find.text("Save"));
    await tester.tap(find.text("Save"));
    await tester.run(const Duration(seconds: 1));

    expect(presses, 1);
    expect(tester.getRect(find.text("Save")), place);
    expect(find.byType(Shimmer, skipOffstage: false), findsNothing);
  });

  testWidgets("a change neither builds nor lays out the content again", (
    tester,
  ) async {
    var builds = 0;
    var layouts = 0;
    final content = LayoutBuilder(
      builder: (context, place) {
        layouts++;
        return Builder(
          builder: (context) {
            builds++;
            return const Text("Ada");
          },
        );
      },
    );
    final state = await show(tester, content: content);

    state.value = _State.content;
    await tester.run(const Duration(seconds: 1));

    expect((builds, layouts), (1, 1));
  });

  testWidgets("content below a cover keeps its state", (tester) async {
    final state = await show(
      tester,
      first: _State.content,
      keepsContent: true,
      content: const Align(child: LabeledTextField("Note")),
    );
    await tester.enterText(find.byType(TextField), "draft");

    state.value = _State.failed;
    await tester.run(const Duration(seconds: 1));
    expect(find.text("draft"), findsNothing);

    state.value = _State.content;
    await tester.pump();
    expect(find.text("draft"), findsOne);
  });

  testWidgets("an answer that comes at once never shows a shape", (
    tester,
  ) async {
    final state = ValueNotifier(false);
    addTearDown(state.dispose);
    await tester.pumpPanel(
      const [],
      at: PanelLocation.component(
        ValueListenableBuilder(
          valueListenable: state,
          builder: (context, ready, _) => StateSwitch(
            content: ready ? const Text("Ada") : null,
            cover: ready ? null : loading,
          ),
        ),
      ),
      settle: false,
      motion: true,
    );
    final bones = find.byWidgetPredicate(
      (widget) => "${widget.runtimeType}" == "_Bones",
      skipOffstage: false,
    );
    for (var frame = 0; frame < 60; frame++) {
      if (frame == 6) state.value = true;
      await tester.pump(_frame);
      for (final shapes in bones.evaluate()) {
        expect(shapes.renderObject, isNot(paints..rrect()), reason: "$frame");
      }
    }
    expect(find.text("Ada"), findsOne);
  });

  testWidgets("turning around on the way never jumps", (tester) async {
    const content = ColoredBox(
      color: Color(0xFF3366FF),
      child: SizedBox.expand(),
    );
    final state = await show(tester, content: content);

    /// The most that any frame changes.
    Future<double> most(int frames) async {
      var before = await _look(tester);
      var most = 0.0;
      for (var frame = 0; frame < frames; frame++) {
        await tester.pump(_frame);
        final now = await _look(tester);
        most = max(most, _difference(before, now));
        before = now;
      }
      return most;
    }

    state.value = _State.content;
    final whole = await most(40);
    expect(whole, greaterThan(0));

    for (final next in [_State.loading, _State.content, _State.empty]) {
      state.value = next;
      expect(await most(9), lessThan(whole * 1.6), reason: next.name);
    }
  });

  testWidgets("one typewriter goes from cover to cover without a jump", (
    tester,
  ) async {
    final state = await show(
      tester,
      content: const Text("Ada"),
      cover: const LoadingScreen(),
      loose: true,
    );
    CharacterPart part() =>
        tester.widget<CharacterView>(find.byType(CharacterView)).part;
    final play = part().play;
    expect(play, isNotNull);

    for (final next in [_State.failed, _State.loading, _State.empty]) {
      var place = part().shown!;
      state.value = next;
      // The one that comes has nothing to show in its first frame.
      await tester.pump();
      await tester.pump(_frame);
      expect(part().play, same(play), reason: next.name);
      for (var frame = 0; frame < 20; frame++) {
        final now = part().shown!;
        expect(
          (now.center - place.center).distance,
          lessThan(24),
          reason: "${next.name}, frame $frame",
        );
        place = now;
        await tester.pump(_frame);
      }
    }
  });

  testWidgets("with reduced motion a change is one short even fade", (
    tester,
  ) async {
    final state = await show(tester, content: const Text("Ada"), reduced: true);

    state.value = _State.content;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 30));
    expect(tester.layers.whereType<ShaderMaskLayer>(), isEmpty);
    await tester.run(const Duration(milliseconds: 200));
    expect(find.byType(Shimmer, skipOffstage: false), findsNothing);
  });

  testWidgets("a list takes its place in a page without moving anything", (
    tester,
  ) async {
    final state = ValueNotifier<AsyncValue<List<String>>>(
      const AsyncValue.loading(),
    );
    addTearDown(state.dispose);
    await tester.pumpPanel(
      const [],
      at: PanelLocation.component(
        SizedBox(
          width: 500,
          height: 500,
          child: ValueListenableBuilder(
            valueListenable: state,
            builder: (context, names, _) => CustomScrollView(
              slivers: [
                const SliverToBoxAdapter(child: Text("Heading")),
                names.sliver(
                  name: "names",
                  sample: const Text("Somebody"),
                  empty: (names) =>
                      names.isEmpty ? const StandIn(title: "No names") : null,
                  builder: (names) => SliverList.list(
                    children: [for (final name in names) Text(name)],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      settle: false,
      motion: true,
    );
    await tester.run(const Duration(seconds: 1));
    expect(find.bySemanticsLabel("Loading names"), findsOne);

    state.value = const AsyncValue.data(["Ada", "Grace"]);
    await tester.pump();
    await tester.pump(_frame);
    final (heading, ada) = (
      tester.getRect(find.text("Heading")),
      tester.getRect(find.text("Ada")),
    );
    await tester.run(const Duration(seconds: 1));
    expect(tester.getRect(find.text("Heading")), heading);
    expect(tester.getRect(find.text("Ada")), ada);

    state.value = const AsyncValue.data([]);
    await tester.run(const Duration(seconds: 1));
    expect(find.text("Ada", skipOffstage: false), findsNothing);
    expect(find.text("No names"), findsOne);

    state.value = AsyncValue.error("offline", StackTrace.empty);
    await tester.run(const Duration(seconds: 1));
    expect(find.text("Names did not load"), findsOne);
  });
}

extension on WidgetTester {
  /// Lets [time] pass one frame at a time.
  Future<void> run(Duration time) async {
    for (var passed = Duration.zero; passed < time; passed += _frame) {
      await pump(_frame);
    }
  }
}

Future<Uint8List> _look(WidgetTester tester) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_picture),
  );
  return (await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 0.1);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    image.dispose();
    return bytes!.buffer.asUint8List();
  }))!;
}

double _difference(Uint8List a, Uint8List b) {
  var sum = 0;
  for (var i = 0; i < a.length; i++) {
    sum += (a[i] - b[i]).abs();
  }
  return sum / a.length;
}

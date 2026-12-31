import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  late ValueNotifier<String> opened;
  final built = <String, int>{};

  Future<void> open(WidgetTester tester) async {
    opened = ValueNotifier("Library");
    addTearDown(opened.dispose);
    built.clear();
    await tester.pumpPanel(
      const [],
      at: PanelLocation.component(
        ValueListenableBuilder(
          valueListenable: opened,
          builder: (context, page, _) => PageSwitch(
            page: page,
            child: Builder(
              builder: (context) {
                built.update(page, (times) => times + 1, ifAbsent: () => 1);
                return Column(
                  children: [
                    Rises(child: Text(page)),
                    Button(label: "Edit $page", onPressed: () {}),
                  ],
                );
              },
            ),
          ),
        ),
      ),
      motion: true,
    );
  }

  testWidgets("the page before leaves while the next one arrives", (
    tester,
  ) async {
    await open(tester);
    expect(tester.layers.whereType<ShaderMaskLayer>(), isEmpty);

    opened.value = "Village";
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 30));
    await tester.pump(const Duration(milliseconds: 30));

    expect(find.text("Library"), findsOneWidget);
    expect(find.text("Village"), findsOneWidget);
    // One front takes the old page away and one brings the new one.
    expect(tester.layers.whereType<ShaderMaskLayer>(), hasLength(2));
    // The new one can be used at once.
    expect(find.text("Edit Village").hitTestable(), findsOneWidget);
    expect(find.text("Edit Library").hitTestable(), findsNothing);
    final before = {...built};

    await tester.pump(const Duration(milliseconds: 30));
    expect(built, before, reason: "the motion only paints");

    await tester.pumpAndSettle();
    expect(find.text("Library"), findsNothing);
    expect(tester.layers.whereType<ShaderMaskLayer>(), isEmpty);
  });

  testWidgets("a page that leaves knows it, also while the same page comes "
      "back", (tester) async {
    await open(tester);
    List<bool> leaves(String page) => [
      for (final text in tester.elementList(find.text(page)))
        PageSwitch.leaves(text),
    ];
    expect(leaves("Library"), [false]);

    for (final page in ["Village", "Library"]) {
      opened.value = page;
      await tester.pump(const Duration(milliseconds: 40));
    }
    expect(leaves("Library"), [true, false]);
    expect(leaves("Village"), [true]);

    await tester.pumpAndSettle();
    expect(leaves("Library"), [false]);
  });

  testWidgets("the keyboard goes along with the page", (tester) async {
    await open(tester);
    FocusNode at(String page) =>
        Focus.of(tester.element(find.text("Edit $page")));
    at("Library").requestFocus();
    await tester.pump();
    expect(at("Library").hasFocus, isTrue);

    opened.value = "Village";
    await tester.pumpAndSettle();

    expect(at("Village").hasFocus, isTrue);
  });

  testWidgets("a page that covers the one before never lets the ground "
      "between them through", (tester) async {
    final page = ValueNotifier(0);
    addTearDown(page.dispose);
    await tester.filmArrival(
      SizedBox(
        width: 600,
        height: 400,
        child: ColoredBox(
          color: Colors.white,
          child: ValueListenableBuilder(
            valueListenable: page,
            builder: (context, page, _) => PageSwitch(
              page: page,
              covers: true,
              child: const ColoredBox(color: Colors.black),
            ),
          ),
        ),
      ),
    );
    final film = await tester.filmChange(() => page.value = 1);
    final middle = tester.getCenter(find.byType(PageSwitch));
    for (var frame = 0; frame < film.length; frame++) {
      for (final place in [middle, middle + const Offset(200, 150)]) {
        expect(film.lightAt(frame, place), lessThan(4), reason: "$frame");
      }
    }
  });

  testWidgets("stepping quickly through pages ends on the last one", (
    tester,
  ) async {
    await open(tester);
    for (final page in ["Village", "Harbor", "Library", "Village"]) {
      opened.value = page;
      await tester.pump(const Duration(milliseconds: 40));
      expect(tester.takeException(), isNull);
    }
    await tester.pumpAndSettle();
    expect(find.text("Village"), findsOneWidget);
    expect(find.text("Library"), findsNothing);
    expect(find.text("Harbor"), findsNothing);
  });

  testWidgets(
    "going back brings the page before with the light, but nothing on it "
    "rises a second time",
    (tester) async {
      final route = AnimationController(
        vsync: tester,
        duration: PageArrival.takes,
      );
      addTearDown(route.dispose);
      await tester.pumpPanel(
        const [],
        at: PanelLocation.component(
          Stack(
            children: [
              PageArrival(
                arriving: kAlwaysCompleteAnimation,
                leaving: route,
                child: const Rises(child: Text("Library")),
              ),
              PageArrival(
                arriving: route,
                leaving: kAlwaysDismissedAnimation,
                child: const Text("Village"),
              ),
            ],
          ),
        ),
        motion: true,
      );
      unawaited(route.forward());
      await tester.pumpAndSettle();

      unawaited(route.reverse());
      await tester.pump();
      var rises = false;
      for (var frame = 0; frame < 6; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        rises |= tester.layers.whereType<TransformLayer>().any(
          (layer) => (layer.transform?.getTranslation().y ?? 0) > 1,
        );
      }

      expect(rises, isFalse);
      // It has begun right away, on both pages.
      expect(tester.layers.whereType<ShaderMaskLayer>(), hasLength(2));
      await tester.pumpAndSettle();
      expect(tester.layers.whereType<ShaderMaskLayer>(), isEmpty);
    },
  );

  for (final still in [false, true]) {
    testWidgets(
      "two pages never show at one place${still ? ", with reduced motion" : ""}",
      (tester) async {
        final next = ValueNotifier(false);
        addTearDown(next.dispose);
        final pages = ColoredBox(
          color: Colors.white,
          child: ValueListenableBuilder(
            valueListenable: next,
            builder: (context, next, _) => PageSwitch(
              page: next,
              child: StripedPage(before: !next),
            ),
          ),
        );
        await tester.pumpPanel(
          const [],
          at: PanelLocation.component(
            still ? ReducedMotion(child: pages) : pages,
          ),
          motion: true,
        );
        final place = tester.getRect(find.byType(PageSwitch));

        final film = await tester.filmChange(() => next.value = true);

        expect(film.length, greaterThan(5));
        expect(film.mixedIn(place), isEmpty);
      },
    );
  }
}

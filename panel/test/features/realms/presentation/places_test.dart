import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  final route = book("Route");
  final other = book("Harbour");
  final intro = page("Intro", book: route, chapter: "Act 1");
  final outro = page("Outro", book: route);
  final far = page("Far away", book: other);

  Future<PanelDriver> open(
    WidgetTester tester, {
    PlaceForm form = PlaceForm.tray,
    Size size = const Size(1600, 1000),
  }) => tester.pumpPanel([
    signedIn(ada, organization: acme),
    realm(books: [route, other], pages: [intro, outro, far]),
    window(size),
    _Form(form),
  ]);

  Future<void> go(PanelDriver panel, skir.ResourceId id) async {
    await panel.openSurface(id);
    await panel.settle();
  }

  String? place(PanelDriver panel) => panel.world.container
      .read(routedResourceProvider(panel.world.requireRealm.scope))
      ?.value;

  List<String?> kept(PanelDriver panel, [PlaceShelf shelf = .pinned]) => [
    for (final it in panel.world.container.read(
      keptPlacesProvider(panel.world.requireRealm.scope, shelf),
    ))
      it?.name,
  ];

  testWidgets("one key pins, and one key goes there and back", (tester) async {
    final panel = await open(tester);
    await go(panel, intro.pageId);
    await panel.press(LogicalKeyboardKey.keyB);
    await go(panel, far.pageId);
    expect(kept(panel), ["Intro"]);

    await panel.press(LogicalKeyboardKey.digit1);
    expect(place(panel), intro.pageId.value);
    await panel.press(LogicalKeyboardKey.digit1);
    expect(place(panel), far.pageId.value);
    await panel.press(LogicalKeyboardKey.digit1);
    expect(place(panel), intro.pageId.value);

    await panel.press(LogicalKeyboardKey.keyB);
    expect(kept(panel), isEmpty);
  });

  testWidgets("a pin and its place work with the pointer alone", (
    tester,
  ) async {
    final panel = await open(tester);
    await go(panel, intro.pageId);
    await tester.tap(find.byIcon(Icons.push_pin_outlined));
    await panel.settle();
    await go(panel, far.pageId);

    await tester.tap(
      find.descendant(of: find.byType(PlaceChip), matching: find.text("Intro")),
    );
    await panel.settle();
    expect(place(panel), intro.pageId.value);
  });

  testWidgets("a page dragged from the sidebar gets a number", (tester) async {
    final panel = await open(tester);
    await go(panel, intro.pageId);

    final drag = await tester.startGesture(
      tester.getCenter(find.text("Outro").first),
      kind: PointerDeviceKind.mouse,
    );
    await drag.moveBy(const Offset(25, 0));
    await tester.pump();
    await drag.moveTo(tester.getCenter(find.byType(PlaceTray)));
    await tester.pump(const Duration(milliseconds: 100));
    await drag.up();
    await panel.settle();

    expect(kept(panel), ["Outro"]);
    expect(place(panel), intro.pageId.value);
  });

  testWidgets("a deleted place gives its number back", (tester) async {
    final panel = await open(tester);
    await go(panel, far.pageId);
    await panel.press(LogicalKeyboardKey.keyB);
    await go(panel, intro.pageId);
    panel.world.requireRealm.remoteChange((edit) => edit.delete(far.pageId));
    await panel.settle();
    expect(kept(panel), ["Far away"]);

    await panel.press(LogicalKeyboardKey.digit1);
    expect(kept(panel), isEmpty);
    expect(place(panel), intro.pageId.value);
  });

  testWidgets("what is opened gets a tab, and closing goes to the next", (
    tester,
  ) async {
    final panel = await open(tester, form: PlaceForm.tabs);
    await go(panel, intro.pageId);
    await go(panel, far.pageId);
    expect(kept(panel, .tabs), containsAllInOrder(["Intro", "Far away"]));

    await panel.press(LogicalKeyboardKey.keyB);
    expect(kept(panel, .tabs), isNot(contains("Far away")));
    expect(place(panel), intro.pageId.value);
  });

  testWidgets("the board pins at any number and goes there", (tester) async {
    final panel = await open(tester, form: PlaceForm.board);
    await go(panel, intro.pageId);
    await panel.graph.shiftPress(LogicalKeyboardKey.keyB);
    expect(find.byType(PlaceBoard), findsOneWidget);
    await panel.press(LogicalKeyboardKey.arrowRight);
    await panel.press(LogicalKeyboardKey.enter);
    expect(kept(panel), [null, "Intro"]);

    await panel.press(LogicalKeyboardKey.escape);
    await go(panel, far.pageId);
    await panel.graph.shiftPress(LogicalKeyboardKey.keyB);
    await panel.press(LogicalKeyboardKey.digit2);
    expect(find.byType(PlaceBoard), findsNothing);
    expect(place(panel), intro.pageId.value);
  });

  testWidgets("a number rests while a person types", (tester) async {
    final panel = await open(tester);
    await go(panel, intro.pageId);
    await panel.press(LogicalKeyboardKey.keyB);
    await go(panel, far.pageId);
    await panel.pressPrimary(LogicalKeyboardKey.keyK);
    await panel.press(LogicalKeyboardKey.digit1);
    expect(place(panel), far.pageId.value);
  });

  Future<PanelDriver> example(
    WidgetTester tester, {
    PlaceForm form = PlaceForm.tray,
  }) => tester.pumpPanel([
    signedIn(ada, organization: acme),
    exampleRealm(),
    window(const Size(1600, 1000)),
    _Form(form),
  ]);
  skir.ResourceId exampleResource(String name) =>
      ExampleRealm.named.firstWhere((it) => it.$1.endsWith(name)).$2;
  final arrival = exampleResource(": Arrival at the quay");

  testWidgets("a canvas comes back as a person left it", (tester) async {
    final panel = await example(tester);
    await go(panel, arrival);
    final canvas = GraphDriver(tester);
    await canvas.pan(const Offset(-140, 60), from: const Offset(0, 150));
    await panel.press(LogicalKeyboardKey.keyB);
    final left = canvas.rectOf("Welcome");

    await go(panel, exampleResource(": Wallet"));
    await panel.press(LogicalKeyboardKey.digit1);
    expect(place(panel), arrival.value);
    expect(canvas.rectOf("Welcome"), rectMoreOrLessEquals(left, epsilon: 1));
  });

  testWidgets("what was selected is selected again", (tester) async {
    final panel = await example(tester);
    final welcome = exampleResource(": welcome");
    await go(panel, arrival);
    await tester.tapAt(GraphDriver(tester).rectOf("Welcome").center);
    await panel.settle();
    await panel.press(LogicalKeyboardKey.keyB);
    expect(kept(panel), ["Welcome"]);

    await go(panel, exampleResource(": Wallet"));
    await panel.press(LogicalKeyboardKey.digit1);
    expect(place(panel), arrival.value);
    expect(panel.world.container.read(selectionProvider).map((it) => it.id), [
      welcome.value,
    ]);
  });

  for (final (form, shelf, target) in [
    (PlaceForm.tray, PlaceShelf.pinned, PlaceTray),
    (PlaceForm.tabs, PlaceShelf.tabs, PlaceTabs),
    (PlaceForm.board, PlaceShelf.pinned, PlaceBoardButton),
  ]) {
    testWidgets("a tag dragged from its canvas goes on the ${form.name}", (
      tester,
    ) async {
      final panel = await example(tester, form: form);
      await go(panel, exampleTagsId);
      final before = GraphDriver(tester).rectOf("Quest");

      final drag = await tester.startGesture(
        before.center,
        kind: PointerDeviceKind.mouse,
      );
      await drag.moveBy(const Offset(25, 0));
      await tester.pump(const Duration(milliseconds: 50));
      await drag.moveTo(tester.getCenter(find.byType(target)));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      await drag.up();
      await panel.settle();

      expect(kept(panel, shelf), contains("Quest"));
      expect(GraphDriver(tester).rectOf("Quest"), before);
      expect(panel.world.requireRealm.saves, isEmpty);
    });
  }

  testWidgets("the keyboard reaches the path below the page", (tester) async {
    final panel = await open(tester);
    await go(panel, intro.pageId);
    final step = find.descendant(
      of: find.byType(PlacePath),
      matching: find.text("Route"),
    );
    bool there() {
      final focus = FocusManager.instance.primaryFocus?.context;
      return focus != null &&
          focus.findAncestorWidgetOfExactType<PlacePath>() != null &&
          find
              .descendant(
                of: find.byElementPredicate((it) => it == focus),
                matching: step,
              )
              .evaluate()
              .isNotEmpty;
    }

    for (var tab = 0; tab < 60 && !there(); tab++) {
      await panel.press(LogicalKeyboardKey.tab);
    }
    expect(there(), isTrue);
    await panel.press(LogicalKeyboardKey.enter);
    expect(place(panel), route.bookId.value);
  });

  testWidgets("nine places leave the pin in view", (tester) async {
    final panel = await open(tester, size: const Size(900, 800));
    final scope = panel.world.requireRealm.scope;
    await go(panel, intro.pageId);
    final places = panel.world.container.read(
      keptPlacesProvider(scope, .pinned).notifier,
    );
    for (var index = 0; index < KeptPlaces.most; index++) {
      places.keep(
        KeptPlace(
          place: RealmPlace(open: skir.ResourceId(value: "gone:$index")),
          name: "A place with a long name $index",
        ),
      );
    }
    await panel.settle();
    expect(find.byIcon(Icons.push_pin_outlined).hitTestable(), findsOneWidget);
  });

  test("long names give way before short ones are cut", () {
    final widths = railWidths([
      (wanted: 200, least: 60),
      (wanted: 50, least: 50),
      (wanted: 120, least: 60),
    ], 250);
    expect(widths[1], 50);
    expect(widths[0], closeTo(widths[2], 1));
    expect(widths.sum, lessThanOrEqualTo(250));
    expect(railWidths([(wanted: 80, least: 40)], 500), [80]);
    expect(railWidths([(wanted: 80, least: 40)], 10), [40]);
  });
}

final class _Form extends Trait {
  const _Form(this.form);

  final PlaceForm form;

  @override
  Slot get slot => const Slot("place form");

  @override
  String get description => "place form ${form.name}";

  @override
  void applyTo(WorldBuilder world) =>
      world.overrides.add(placeFormProvider.overrideWithValue(form));
}

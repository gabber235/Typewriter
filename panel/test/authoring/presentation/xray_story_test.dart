import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

/// What the card tells that a person gets by pointing, as Kotlin published it.
void main() {
  final content = ExampleRealm.conformance.content;

  skir.ResourceId entry(String name) =>
      content.named.firstWhere((it) => it.$1.endsWith(": $name")).$2;

  final bakery = entry("Bread at the quay");
  final fish = entry("Fish of the day");
  final sign = entry("To the lighthouse");

  Future<void> point(
    WidgetTester tester,
    skir.ResourceId entry, {
    XRayState? state,
    List<XRayPath> paths = const [],
    double width = 400,
    AuthoringDocument? of,
  }) async {
    final document = of ?? content.document;
    final page = XRaySaid(document).on(
      PageXRay(
        player: "Steve",
        states: {entry: ?state},
        paths: [for (final path in paths) RememberedPath(path: path)],
      ),
    );
    await tester.pumpPanel(
      const [],
      at: PanelLocation.component(
        Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: width),
            child: XRayStory(
              document: document,
              entry: entry,
              player: "Steve",
              state: page.states[entry],
              visits: page.visitsOf(entry),
              nameOf: (it) => it == sign ? "To the lighthouse" : "This card",
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
  }

  XRayPath path(
    skir.ResourceId entry, {
    skir.ResourceId? from,
    String? told,
    Duration ago = const Duration(minutes: 3),
  }) {
    final at = clock.now().subtract(ago);
    return XRayPath(
      trigger: XRayTrigger(entry: from ?? entry, event: "sale"),
      run: "$ago",
      moments: [
        if (from != null)
          XRayMoment(
            id: "0",
            entry: from,
            at: at.subtract(const Duration(milliseconds: 400)),
          ),
        XRayMoment(
          id: "1",
          entry: entry,
          at: at,
          event: "sale",
          told: told,
          causes: {if (from != null) "0"},
          gave: const {"price": "4"},
        ),
      ],
    );
  }

  testWidgets("a type that says nothing about the card has all of it", (
    tester,
  ) async {
    await point(
      tester,
      sign,
      state: XRayState(entry: sign, holds: false, told: "Nobody near"),
      paths: [
        path(sign, told: "Pointed the way"),
        path(sign, from: sign, ago: const Duration(minutes: 8)),
      ],
    );

    for (final words in [
      "To the lighthouse",
      "Not true for Steve now",
      "Nobody near",
      "Happened 3 min ago",
      "Pointed the way",
      "price",
      "4",
      "Also 8 min ago, from To the lighthouse",
    ]) {
      expect(find.text(words), findsOneWidget, reason: words);
    }
    expect(find.byType(XRaySign), findsOneWidget);
  });

  testWidgets("its title is its own name, or its kind when it has none", (
    tester,
  ) async {
    await point(tester, fish, paths: [path(fish)]);
    expect(find.text("Fish of the day"), findsOneWidget);

    final document = content.document;
    final record = document.resource(fish)!;
    final nameless = document.copyWith(
      entries: {
        ...document.entries,
        fish: skir.AuthoringResource(
          id: fish,
          content:
              (record.toMutable()
                    ..fields = record.fields.where((it) => it.name != "name"))
                  .toFrozen(),
        ),
      },
    );
    await point(tester, fish, paths: [path(fish)], of: nameless);
    expect(find.text("Fish Stall"), findsOneWidget);
  });

  testWidgets("what led to it stands with what happened", (tester) async {
    await point(tester, fish, paths: [path(fish, from: sign)]);

    expect(find.text("0.4 s after To the lighthouse"), findsOneWidget);
    expect(find.text("Sold something"), findsOneWidget);
  });

  testWidgets(
    "a family adds a row, and a type below it changes only that row",
    (tester) async {
      await point(tester, fish, paths: [path(fish)]);
      expect(find.text("Pay at the till"), findsOneWidget);
      expect(find.text("Happened 3 min ago"), findsOneWidget);

      await point(tester, bakery, paths: [path(bakery)]);
      expect(find.text("Pay at the till"), findsNothing);
      expect(find.text("The till takes 4 coins"), findsOneWidget);
      expect(find.text("4 coins for bread"), findsOneWidget);
      expect(find.text("Happened 3 min ago"), findsOneWidget);
      expect(find.text("price"), findsOneWidget);
    },
  );

  testWidgets("words that do not fit go on below", (tester) async {
    await point(
      tester,
      sign,
      state: XRayState(entry: sign, holds: false, told: "Nobody near"),
      paths: [path(sign, from: sign, told: "Pointed the way to the harbour")],
      width: 120,
    );

    expect(find.text("Not true for Steve now"), findsOneWidget);
  });

  testWidgets("the words follow the time", (tester) async {
    await point(tester, sign, paths: [path(sign)]);
    await tester.pump(const Duration(minutes: 1));

    expect(find.text("Happened 4 min ago"), findsOneWidget);
  });
}

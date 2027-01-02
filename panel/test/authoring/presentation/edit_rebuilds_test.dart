import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

const _own = "Simple Message Action: calm_sea";
const _other = "Simple Message Action: storm_warning";

/// An element that [_own] leads to.
const _linked = "Simple Message Action: ask_about_the_light";
const _linkedName = "Ask about the light";

/// What one edit draws again of a page with its tree, graph and inspector. Ada
/// has [_own] selected, so the inspector shows it, and [_other] is beside it on
/// the same page.
void main() {
  testWidgets("another element", (tester) async {
    final panel = await _open(tester);
    for (final edit in [
      () => panel.rename(_other, "gentle_breeze"),
      () => panel.reword(_other),
    ]) {
      final drawn = await _DrawnAgain.during(panel, edit);
      expect(drawn.words(ResourceTree), isEmpty);
      expect(drawn.words(Graph), {"Gentle breeze"});
      // What links fill in names where they come from, which is cheap to draw.
      expect(
        drawn.words(
          AuthoredResourceEditor,
          outside: const [Graph, IncomingLinksTable],
        ),
        isEmpty,
      );
      expect(drawn.fields, isEmpty);
      expect(drawn.count, lessThan(2000));
    }
  });

  testWidgets("the inspected element", (tester) async {
    final panel = await _open(tester);
    final reworded = await _DrawnAgain.during(panel, () => panel.reword(_own));
    expect(reworded.words(ResourceTree), isEmpty);
    expect(reworded.words(Graph), {
      "Calm sea",
      "The sea is elsewhere. Too calm.",
    });
    expect(reworded.fields.toSet(), {"The sea is elsewhere. Too calm."});

    final renamed = await _DrawnAgain.during(
      panel,
      () => panel.rename(_own, "gentle_breeze"),
    );
    expect(renamed.words(ResourceTree), isEmpty);
    expect(renamed.words(Graph), {"Gentle breeze"});
    expect(renamed.fields.toSet(), {"gentle_breeze"});
  });

  group("what is shown of another resource follows it:", () {
    testWidgets("the name of a linked element", (tester) async {
      final panel = await _open(tester);
      expect(_shown(AuthoredResourceInspection), contains(_linkedName));
      final before = _count(AuthoredResourceInspection, _linkedName);
      expect(before, greaterThan(1), reason: "on its card and in the field");

      panel.rename(_linked, "ask_the_keeper");
      await panel.settle();

      expect(_count(AuthoredResourceInspection, _linkedName), 0);
      expect(_count(AuthoredResourceInspection, "Ask the keeper"), before);
    });

    testWidgets("the name of the page", (tester) async {
      final panel = await _open(tester);
      const name = "Arrival at the quay";
      await panel.tapOn(find.text("Configuration"));
      final parts = [ResourceTree, PlacePath, AuthoredResourceInspection];
      for (final part in parts) {
        expect(_shown(part), contains(name), reason: "$part");
      }

      panel.rename("Sequence: $name", "Landfall");
      await panel.settle();

      for (final part in parts) {
        expect(_shown(part), isNot(contains(name)), reason: "$part");
        expect(_shown(part), contains("Landfall"), reason: "$part");
      }
    });

    testWidgets("a linked element that is gone", (tester) async {
      final panel = await _open(tester);
      expect(
        panel.container
            .read(realmEditingProvider(_scope))
            .edit(
              label: "Delete",
              apply: (edit) => edit.delete(_named(_linked)),
            ),
        isA<EditStaged>(),
      );
      await panel.settle();
      expect(_shown(AuthoredResourceInspection), isNot(contains(_linkedName)));
    });

    testWidgets("a problem", (tester) async {
      final panel = await _open(tester);
      final wrong = find.descendant(
        of: find.byType(Graph),
        matching: find.byWidgetPredicate(
          (it) => it is ResourceNode && it.problems.isNotEmpty,
        ),
      );
      expect(wrong, findsNothing);

      panel.empty(_other);
      await panel.settle();
      expect(wrong, findsOneWidget);
    });
  });
}

int _count(Type part, String words) =>
    _shown(part).where((it) => it == words).length;

List<String> _shown(Type part) => [
  for (final element
      in find
          .descendant(of: find.byType(part), matching: find.byType(RichText))
          .evaluate())
    (element.widget as RichText).text.toPlainText(),
];

/// The widgets that were there before something happened and were built again
/// because of it, until nothing moves anymore.
final class _DrawnAgain {
  final _built = <({Widget widget, List<Type> around})>[];

  static Future<_DrawnAgain> during(
    PanelDriver panel,
    void Function() happens,
  ) async {
    final PanelDriver(:tester, :world) = panel;
    final saves = world.requireRealm.saves.length;
    final drawn = _DrawnAgain();
    final there = tester.allElements.toSet();
    debugOnRebuildDirtyWidget = (element, _) {
      if (!there.contains(element)) return;
      final around = <Type>[];
      element.visitAncestorElements((it) {
        around.add(it.widget.runtimeType);
        return true;
      });
      drawn._built.add((widget: element.widget, around: around));
    };
    try {
      happens();
      // A save that is confirmed comes after the last frame of the edit.
      for (
        var frame = 0;
        frame < 40 || tester.binding.hasScheduledFrame;
        frame++
      ) {
        await tester.pump(const Duration(milliseconds: 16));
      }
    } finally {
      debugOnRebuildDirtyWidget = null;
    }
    expect(world.requireRealm.saves, hasLength(saves + 1));
    return drawn;
  }

  int get count => _built.length;

  /// The words in [part] that were drawn again.
  Set<String> words(Type part, {List<Type> outside = const []}) => {
    for (final (:widget, :around) in _built)
      if (around.contains(part) && !outside.any(around.contains))
        if (widget case Text(:final data, :final textSpan))
          data ?? textSpan!.toPlainText(),
  };

  /// What is in the input fields that were drawn again.
  List<String> get fields => [
    for (final (:widget, around: _) in _built)
      if (widget case EditableText(:final controller)) controller.text,
  ];
}

extension on PanelDriver {
  void rename(String named, String name) =>
      _set(_at(named, "name"), (_) => skir.DataValue.wrapStringValue(name));

  /// Changes one word of what the element says.
  void reword(String named) => _set(
    _at(named, "message"),
    (said) => skir.DataValue.serializer.fromJsonCode(
      skir.DataValue.serializer
          .toJsonCode(said)
          .replaceFirst(RegExp("calm tonight|the lighthouse"), "elsewhere"),
    ),
  );

  /// Takes away what the element says, which it needs.
  void empty(String named) =>
      _set(_at(named, "message"), (_) => skir.DataValue.unfilled);

  void _set(
    skir.ValueLocation at,
    skir.DataValue Function(skir.DataValue before) change,
  ) {
    final before =
        (working.read(at) as PortablePathValue<skir.DataValue>).value;
    final after = change(before);
    expect(after, isNot(before));
    final staged = container
        .read(realmEditingProvider(_scope))
        .edit(label: "Change it", apply: (edit) => edit.set(at, after));
    expect(staged, isA<EditStaged>());
  }
}

skir.ValueLocation _at(String named, String field) => skir.ValueLocation(
  resource: _named(named),
  path: editorRootPath.field(field),
);

skir.ResourceId _named(String named) =>
    ExampleRealm.named.firstWhere((it) => it.$1 == named).$2;

Future<PanelDriver> _open(WidgetTester tester) async {
  final panel = await tester.pumpPanel(
    [
      signedIn(ada, organization: acme),
      exampleRealm(),
      selected([AuthoringResourceIdentifier.inScope(_scope, _named(_own))]),
      window(const Size(1800, 1100)),
    ],
    at: PanelLocation.route(
      const RealmRouteTree().surface(
        _scope,
        ExampleRealm.document.open(_named(_own)),
      ),
    ),
  );
  await panel.settle();
  return panel;
}

final _scope = AuthoringScope(
  organizationId: acme.organizationId,
  realmId: skir.recordId("realm_instance:main"),
);

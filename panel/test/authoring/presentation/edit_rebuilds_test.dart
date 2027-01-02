import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

/// How much of the panel one edit rebuilds.
void main() {
  testWidgets("measure", (tester) async {
    final panel = await _open(tester, "Simple Message Action: calm_sea");
    const own = "Simple Message Action: calm_sea";
    const other = "Simple Message Action: storm_warning";
    for (final (name, edit) in [
      ("name of the inspected element", () => _write(panel, own, "name")),
      ("name of another element", () => _write(panel, other, "name")),
      ("message of the inspected element", () => _say(panel, own)),
      ("message of another element", () => _say(panel, other)),
    ]) {
      final counted = await _Rebuilds.during(tester, edit);
      debugPrint("=== $name\n$counted");
    }
  });
}

/// The widgets that were built again, in the order that happened.
final class _Rebuilds {
  final _built = <({List<Type> above, String starter, int frame})>[];
  var _frame = 0;

  static Future<_Rebuilds> during(
    WidgetTester tester,
    void Function() edit,
  ) async {
    final rebuilds = _Rebuilds();
    final starters = <Element, String>{};
    final there = tester.allElements.toSet();
    debugOnRebuildDirtyWidget = (element, _) {
      if (!there.contains(element)) return;
      final above = <Type>[];
      Element? parent;
      element.visitAncestorElements((it) {
        // Only these tell that they build.
        if (it is ComponentElement) parent ??= it;
        above.add(it.widget.runtimeType);
        return true;
      });
      final type = element.widget.runtimeType;
      final starter = starters[element] = element.dirty
          ? "$type < ${above.where(_ours).take(3).join(" < ")}"
          : starters[parent] ?? "?? $type";
      rebuilds._built.add((
        above: above,
        starter: starter,
        frame: rebuilds._frame,
      ));
    };
    try {
      edit();
      do {
        starters.clear();
        await tester.pump(const Duration(milliseconds: 16));
        rebuilds._frame++;
      } while (tester.binding.hasScheduledFrame || rebuilds._frame < 40);
    } finally {
      debugOnRebuildDirtyWidget = null;
    }
    return rebuilds;
  }

  int within(Type part) => _built.where((it) => it.above.contains(part)).length;

  @override
  String toString() => [
    "all ${_built.length}",
    "tree ${within(ResourceTree)}",
    "graph ${within(Graph)}",
    "inspector ${within(AuthoredResourceInspection)}",
    for (final MapEntry(key: frame, value: built)
        in _built.groupListsBy((it) => it.frame).entries) ...[
      "FRAME $frame: ${built.length}",
      for (final (starter, count) in [
        for (final MapEntry(:key, :value)
            in built.groupListsBy((it) => it.starter).entries)
          (key, value.length),
      ].sortedBy<num>((it) => -it.$2))
        "  $count x $starter",
    ],
  ].join("\n");

  static bool _ours(Type type) => !const [
    "Builder",
    "Semantics",
    "Padding",
    "Column",
    "Row",
    "Flexible",
    "Expanded",
    "KeyedSubtree",
    "Stack",
    "Positioned",
    "SizedBox",
  ].contains("$type");
}

skir.ValueLocation _at(String named, String field) => skir.ValueLocation(
  resource: _named(named),
  path: editorRootPath.field(field),
);

void _set(PanelDriver panel, skir.ValueLocation at, skir.DataValue value) {
  final result = panel.container
      .read(realmEditingProvider(_scope))
      .edit(label: "Change it", apply: (edit) => edit.set(at, value));
  debugPrint("result: $result ================");
}

void _write(PanelDriver panel, String named, String field) => _set(
  panel,
  _at(named, field),
  skir.DataValue.wrapStringValue("another_name"),
);

/// Changes one letter of what the element says.
void _say(PanelDriver panel, String named) {
  final at = _at(named, "message");
  final said =
      (panel.working.read(at) as PortablePathValue<skir.DataValue>).value;
  final code = skir.DataValue.serializer.toJsonCode(said);
  debugPrint("said: $code");
  _set(
    panel,
    at,
    skir.DataValue.serializer.fromJsonCode(
      code.replaceFirst(RegExp("calm tonight|the lighthouse"), "elsewhere"),
    ),
  );
}

skir.ResourceId _named(String named) =>
    ExampleRealm.named.firstWhere((it) => it.$1 == named).$2;

Future<PanelDriver> _open(WidgetTester tester, String named) async {
  final resource = _named(named);
  final panel = await tester.pumpPanel(
    [
      signedIn(ada, organization: acme),
      exampleRealm(),
      selected([AuthoringResourceIdentifier.inScope(_scope, resource)]),
      window(const Size(1800, 1100)),
    ],
    at: PanelLocation.route(
      const RealmRouteTree().surface(
        _scope,
        ExampleRealm.document.open(resource),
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

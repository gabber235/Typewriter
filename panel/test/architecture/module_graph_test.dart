import "dart:io";

import "package:flutter_test/flutter_test.dart";
import "package:typewriter_testkit/architecture.dart";
import "package:typewriter_testkit/testing.dart";

/// Widgets that wait for the place they were made for, and which place that is.
const _comingUp = <String, String>{};

const _nightOnly = "runs at night with TYPEWRITER_CASES=full";

void main() {
  final full = Cases.now == Cases.full;
  final nightSkip = full ? null : _nightOnly;

  const routeUse = """
import "package:typewriter_panel/typewriter_panel.dart";

PageRouteInfo<Object?> organizationHome() =>
    OrganizationRoute(organizationId: "organization");
""";
  const fixtures = {
    "shared/editors/application/selection_fixture.dart": """
import "package:typewriter_panel/typewriter_panel.dart";

Object selected(Ref ref) => ref.watch(selectionProvider);
""",
    "shared/navigation/application/route_fixture.dart": routeUse,
    "authoring/application/route_fixture.dart": routeUse,
    "features/realms/application/route_fixture.dart": routeUse,
    "features/realms/application/amount_fixture.dart": """
class Amount {
  const Amount(this.value);
  final int value;
  Amount operator +(Amount other) => Amount(value + other.value);
  Amount operator -() => Amount(-value);
  int operator [](int index) => value;
  void operator []=(int index, int next) {}
  int call() => value;
}

const amount = Amount(1);
""",
    "shared/utilities/application/amount_fixture.dart": """
import "package:typewriter_panel/features/realms/application/amount_fixture.dart"
    as feature;

int use() {
  final a = feature.amount;
  final sum = a + a;
  final negated = -a;
  a[0] = a[1];
  final Object object = a;
  if (object case feature.Amount(:final value)) return value + sum() + negated();
  final callable = a;
  final int Function() tearOff = callable;
  return tearOff();
}
""",
    "shared/utilities/application/use_fixture.dart": """
import "package:flutter/widgets.dart";

/// Mentions [Mentioned] without building it.
void main() => runApp(const Built());

class Built extends StatefulWidget {
  const Built({super.key});
  State<Built> createState() => _BuiltState();
}

class _BuiltState extends State<Built> {
  Widget build(BuildContext context) => context.part;
}

extension on BuildContext {
  Widget get part => const _Part();
}

class _Part extends StatelessWidget {
  const _Part();
  Widget build(BuildContext context) => const SizedBox();
}

class Mentioned extends StatelessWidget {
  const Mentioned({super.key});
  Widget build(BuildContext context) => const PartOfMentioned();
}

class PartOfMentioned extends StatelessWidget {
  const PartOfMentioned({super.key});
  Widget build(BuildContext context) => const SizedBox();
}

abstract class Base extends StatelessWidget {
  const Base({super.key});
}

class Passes extends InheritedWidget {
  const Passes({required super.child, super.key});
  bool updateShouldNotify(Passes oldWidget) => false;
}
""",
  };

  late final parseScanner = ParseModuleScanner(fixtures: fixtures);
  // The panel and the fixtures share one analysis; analyzing the panel is slow.
  late final scanner = ModuleScanner(fixtures: fixtures);

  test("the declared module graph is acyclic", () {
    expect(cyclesIn(panelModules), isEmpty);
  });

  test("every panel library belongs to a declared module", () {
    final unmapped = Directory("lib")
        .listSync(recursive: true)
        .whereType<File>()
        .where(
          (file) =>
              file.path.endsWith(".dart") && !isGeneratedOrBarrel(file.path),
        )
        .where(
          (file) => tryModuleOf(file.path.substring("lib/".length)) == null,
        )
        .map((file) => file.path);
    expect(unmapped, isEmpty);
  });

  test("only the dependency library and main own root files", () {
    expect(tryModuleOf("dependencies.dart")?.path, "dependencies");
    expect(tryModuleOf("main.dart")?.path, "app");
    expect(tryModuleOf("helpers.dart"), isNull);
  });

  test("modules depend only on modules below them", () async {
    final scan = await parseScanner.scanPanel();
    expect(scan.unresolved, isEmpty);
    // Positive control: if parsing silently failed, no edge would be seen.
    expect(scan.observed, contains(("shared/ui", "shared/theme")));
    expect(scan.violations.map((violation) => "$violation"), isEmpty);
  });

  late final panel = scanner.scanPanel();

  test(
    "modules depend only on modules below them with types",
    () async {
      final scan = await panel;
      expect(scan.unresolved, isEmpty);
      // Positive control: if resolution silently failed, no edge would be seen at all.
      expect(scan.observed, contains(("shared/ui", "shared/theme")));
      expect(scan.violations.map((violation) => "$violation"), isEmpty);
    },
    timeout: const Timeout(Duration(minutes: 5)),
    skip: nightSkip,
  );

  test(
    "the panel uses every widget it declares",
    () async {
      final scan = await panel;
      final unused = scan.uses.unusedWidgets().map((widget) => "$widget");
      bool planned(String widget) =>
          _comingUp.keys.any((name) => widget.startsWith("$name in "));
      expect(
        _comingUp.keys.where(
          (name) => !unused.any((widget) => widget.startsWith("$name in ")),
        ),
        isEmpty,
        reason: "the panel uses these now, so remove them from _comingUp",
      );
      expect(
        // One text, since a failure cuts a long list off.
        unused.where((widget) => !planned(widget)).join("\n"),
        isEmpty,
        reason:
            "nothing reachable from main.dart builds these widgets. Delete them "
            "with their tests and stories; tests, the test kit and stories do "
            "not count as use",
      );
    },
    timeout: const Timeout(Duration(minutes: 5)),
    skip: nightSkip,
  );

  test("a fixture may not hide a panel library", () {
    expect(
      () => ParseModuleScanner(fixtures: {"main.dart": ""}),
      throwsA(
        isA<ArgumentError>().having(
          (error) => error.message,
          "message",
          "The fixture main.dart would hide a panel library",
        ),
      ),
    );
    if (full) {
      expect(
        () => ModuleScanner(fixtures: {"main.dart": ""}),
        throwsA(
          isA<ArgumentError>().having(
            (error) => error.message,
            "message",
            "The fixture main.dart would hide a panel library",
          ),
        ),
      );
    }
  });

  test("a fixture the analysis excludes is not skipped silently", () {
    final scanner = ModuleScanner(
      fixtures: {"shared/theme/excluded_fixture.g.dart": ""},
    );
    expect(
      scanner.scanFixtures(),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          "message",
          contains("excluded_fixture.g.dart"),
        ),
      ),
    );
  }, skip: nightSkip);

  void layeringRules(
    String label,
    Future<ModuleScan> Function() scanFixtures, {
    String? skip,
  }) {
    group("the layering rule ($label)", () {
      late final ModuleScan scan;
      setUpAll(() async => scan = await scanFixtures());

      test("parses or resolves its fixtures", () {
        expect(scan.unresolved, isEmpty);
      });

      test("shared code may not build a feature route", () {
        expect(
          scan.symbolsIn("shared/navigation/application/route_fixture.dart"),
          contains("OrganizationRoute"),
        );
      });

      test("authoring may not build a feature route", () {
        expect(
          scan.symbolsIn("authoring/application/route_fixture.dart"),
          contains("OrganizationRoute"),
        );
      });

      test("features may build routes", () {
        expect(
          scan.symbolsIn("features/realms/application/route_fixture.dart"),
          isEmpty,
        );
      });

      test("shared editors may not read the selection", () {
        expect(
          scan.symbolsIn("shared/editors/application/selection_fixture.dart"),
          contains("selectionProvider"),
        );
      });
    }, skip: skip);
  }

  layeringRules("parse", parseScanner.scanFixtures);

  // At night, run the exact same rule fixtures against the typed scanner too
  // so both scanners stay aligned.
  late final typedFixtures = scanner.scanFixtures();
  layeringRules("typed", () => typedFixtures, skip: nightSkip);

  group("the typed reference rule", () {
    late final ModuleScan scan;
    setUpAll(() async => scan = await typedFixtures);

    test("a widget only documentation or an unused widget names is unused", () {
      expect(
        scan.uses
            .unusedWidgets(
              library: "shared/utilities/application/use_fixture.dart",
            )
            .where((widget) => widget.file.endsWith("use_fixture.dart"))
            .map((widget) => widget.name),
        ["Mentioned", "PartOfMentioned"],
      );
    });

    test("operators, indexes, pattern fields and implicit calls count", () {
      expect(
        scan.symbolsIn("shared/utilities/application/amount_fixture.dart"),
        containsAll(["+", "unary-", "[]", "[]=", "value", "call"]),
      );
    });
  }, skip: nightSkip);
}

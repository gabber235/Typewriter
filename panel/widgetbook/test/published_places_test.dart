import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";
import "package:widgetbook_workspace/data/authoring/drawn_fields.dart";
import "package:widgetbook_workspace/data/authoring/published_catalog.dart";
import "package:widgetbook_workspace/support/explorer/panel_sight.dart";

/// The catalog explorer promises an example from the catalog alone. These open
/// the real forms and look whether what it promised is there.
void main() {
  final published = PublishedCatalog.shipped;
  final document = published.document;

  testWidgets("a form draws the fields its layout is said to draw", (
    tester,
  ) async {
    final drawn = DrawnFields(document.catalog);
    final oneOfEach = {
      for (final entry in document.entries.values)
        entry.content.configuration.definition: entry,
    };
    final wrong = <String>[];

    await _openForms(tester, document, oneOfEach.values.map((it) => it.id), (
      resource,
      sight,
    ) {
      final type = document.resource(resource)!.configuration;
      for (final field in document.catalog.fields(type)) {
        final name = field.template.key;
        final shows = sight.hasPlace(
          skir.ValueLocation(
            resource: resource,
            path: skir.ValuePath(
              segments: [skir.PathSegment.createField(name: name)],
            ),
          ),
        );
        if (shows != drawn.of(type).contains(name)) {
          wrong.add(
            "${document.catalog.typeDefinitionName(type.definition)}: $name "
            "${shows ? "shows" : "does not show"}",
          );
        }
      }
    });

    expect(wrong.join("\n"), isEmpty);
  });

  const slices = 4;
  for (var slice = 0; slice < slices; slice++) {
    testWidgets("a value shows in the form it is said to be in, "
        "${slice + 1} of $slices", (tester) async {
      final promised = <skir.ResourceId, Set<(String, skir.ValueLocation)>>{};
      for (final part in published.parts) {
        for (final location in [
          if (part.example case ShownPart(:final location)) location,
          ?part.start,
        ]) {
          if (location.path.segments.isEmpty) continue;
          (promised[location.resource] ??= {}).add((part.name, location));
        }
      }
      expect(promised.length, greaterThan(100));
      final silent = <String>[];

      await _openForms(
        tester,
        document,
        [
          for (final (index, resource) in promised.keys.indexed)
            if (index % slices == slice) resource,
        ],
        (resource, sight) {
          for (final (name, location) in promised[resource]!) {
            if (!sight.hasPlace(location)) {
              silent.add("$name at ${location.path.diagnosticLabel}");
            }
          }
        },
      );

      expect(silent.join("\n"), isEmpty);
    });
  }
}

/// Opens the form of each of [resources] in one panel.
Future<void> _openForms(
  WidgetTester tester,
  AuthoringDocument document,
  Iterable<skir.ResourceId> resources,
  void Function(skir.ResourceId resource, PanelSight sight) look,
) async {
  final panel = await tester.pumpPanel([
    signedIn(ada, organization: acme),
    exampleRealm(content: document),
  ]);
  final workspace = await panel.openEditing();
  final open = ValueNotifier(resources.first);
  addTearDown(open.dispose);
  await panel.showAbove(
    Scaffold(
      body: SingleChildScrollView(
        key: const ValueKey("form"),
        child: ValueListenableBuilder(
          valueListenable: open,
          builder: (context, resource, _) => AuthoredResourceInspection(
            key: ValueKey(resource),
            resource: resource,
            workspace: workspace,
            commands: panel.world.requireRealm.commands,
          ),
        ),
      ),
    ),
  );
  for (final (index, resource) in resources.indexed) {
    // Closed forms are only collected while real time passes.
    if (index % 40 == 0) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
    }
    open.value = resource;
    await tester.pump(const Duration(milliseconds: 60));
    look(
      resource,
      PanelSight(tester.element(find.byKey(const ValueKey("form")))),
    );
  }
  await panel.settle();
}

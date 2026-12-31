import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";
import "package:widgetbook_workspace/data/authoring/catalog_facts.dart";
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

    final forms = Cases.now.of([
      for (final entry in oneOfEach.values) entry.id,
    ], short: 6);

    await _openForms(tester, document, forms, (resource, sight) {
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
    testWidgets("the forms show what is said to be in them, and nothing that "
        "is said to show nowhere, ${slice + 1} of $slices", (tester) async {
      final promised = <skir.ResourceId, Set<(PublishedPart, _At)>>{};
      for (final part in published.parts) {
        // The other layouts are for pages, cards and searches.
        if (part is PublishedLook &&
            part.role != skir.PresentationRole.inspector) {
          continue;
        }
        for (final location in [
          if (part.example case ShownPart(:final location)) location,
          ?part.start,
        ]) {
          (promised[location.resource] ??= {}).add((part, location));
        }
      }
      final unseen = [
        for (final part in published.parts)
          if (part.example is UnseenPart) part,
      ];
      final forms = _withForm(document).toSet();
      expect(promised.length, greaterThan(100));
      expect(unseen, isNotEmpty);
      expect(promised.keys.toSet().difference(forms), isEmpty);
      final wrong = <String>{};

      await _openForms(
        tester,
        document,
        Cases.now.of([
          for (final (index, resource) in forms.indexed)
            if (index % slices == slice) resource,
        ], short: 6),
        (resource, sight) async {
          final where = document.catalog.typeDefinitionName(
            document.resource(resource)!.configuration.definition,
          );
          final here = promised[resource] ?? const {};
          for (final (part, location) in here) {
            if (location.path.segments.isNotEmpty &&
                !sight.hasPlace(location)) {
              wrong.add(
                "${part.name} is not at ${location.path.diagnosticLabel} in "
                "$where",
              );
            }
          }

          while (sight.unfold()) {
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 400));
          }
          for (final (part, _) in here) {
            if (part is PublishedLook && !sight.draws(part.material)) {
              wrong.add("the layout ${part.name} is not in $where");
            }
          }
          final types = _typesIn(document, resource, sight);
          for (final part in unseen) {
            final drawn = switch (part) {
              PublishedLook(:final material) => sight.draws(material),
              PublishedTypePart(:final type) => types.contains(
                type!.definition.id,
              ),
            };
            if (drawn) wrong.add("${part.name} shows in $where");
          }
        },
      );

      expect(wrong.join("\n"), isEmpty);
    });
  }
}

typedef _At = skir.ValueLocation;

/// What a person can open the form of. A book opens as one form without room
/// beside it for the form of what belongs to it, such as its points.
Iterable<skir.ResourceId> _withForm(AuthoringDocument document) =>
    document.entries.keys.where(
      (resource) => switch (document.open(resource)) {
        ResourceTarget(:final routed, selected: _?) =>
          document.catalog.declaresPresentation(
            document.resource(routed)!.configuration,
            skir.PresentationRole.workspace,
          ),
        _ => true,
      },
    );

/// Every type of what the form of [resource] shows, with all it is a kind of. A
/// value shows as soon as one of its fields does.
Set<skir.TypeDefinitionId> _typesIn(
  AuthoringDocument document,
  skir.ResourceId resource,
  PanelSight sight,
) {
  final catalog = document.catalog;
  final record = document.resource(resource)!;
  final whole = catalog.valueInEffect(record);
  final types = <skir.TypeSelection>{};
  for (final location in sight.places) {
    if (location.resource != resource) continue;
    final segments = location.path.segments.toList();
    for (var length = 1; length <= segments.length; length++) {
      final path = skir.ValuePath(segments: segments.take(length));
      final declared = catalog
          .valueTypeAt(record.configuration, path, value: whole)
          .withoutNullableWrappers;
      if (declared is skir.TypeUse_namedWrapper) {
        types.add(selectionOfUse(declared.value));
      }
      if (whole.editorValueAt(path)?.authoredActualType case final actual?) {
        types.add(selectionOfUse(actual));
      }
    }
  }
  return {
    // A value that is a page or a section by its type alone is not on the page
    // of one, so it shows nothing of it.
    for (final type in types)
      if (!catalog.isResource(type)) ...[
        type.definition,
        ...catalog.nominalDefinitions(type),
      ],
  };
}

/// Opens the form of each of [resources] in one panel.
Future<void> _openForms(
  WidgetTester tester,
  AuthoringDocument document,
  Iterable<skir.ResourceId> resources,
  FutureOr<void> Function(skir.ResourceId resource, PanelSight sight) look,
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
    await look(
      resource,
      PanelSight(tester.element(find.byKey(const ValueKey("form")))),
    );
  }
  await panel.settle();
}

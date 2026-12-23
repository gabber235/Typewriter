import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  test("projecting some rows of a collection looks up only those resources, "
      "and gives them as the whole collection does", () {
    final graph = TagGraph(
      graph: {
        for (final name in ["four", "one", "three", "two"])
          "tag:$name": const [],
      },
    );
    final host = graph.scope.host! as PortableCollectionProjectionHost;
    PortableCollectionProjection project(
      PortableAuthoringView view, {
      Set<skir.ResourceId>? among,
    }) => host.projectCollection(
      "tags",
      among: among,
      material: graph.material,
      context: PortableInvocationContext(
        bindings: const {},
        catalogGeneration: graph.document.generation,
        queries: PortableExpressionQueries(
          catalog: graph.document.catalog,
          authored: view,
        ),
      ),
    );
    final three = skir.ResourceId(value: "tag:three");
    final one = skir.ResourceId(value: "tag:one");
    final whole = project(graph.document);
    expect(whole.rows.map((row) => row.resource.value), [
      "tag:four",
      "tag:one",
      "tag:three",
      "tag:two",
    ]);

    final some = project(
      _KeyedReads(graph.document),
      among: {
        three,
        skir.ResourceId(value: "tag:gone"),
        one,
      },
    );

    expect(some.problem, isNull);
    expect(some.rows, [
      for (final row in whole.rows)
        if (row.resource == one || row.resource == three) row,
    ]);
  });

  test(
    "an omitted field follows its default in the row, the key and whether it "
    "can be chosen, while an explicit null or unfilled value stays",
    () {
      final graph = TagGraph(
        defaultName: "Plain",
        graph: {
          for (final name in ["explicit", "null", "omitted", "one", "unfilled"])
            "tag:$name": const [],
        },
      );
      final plain = skir.DataValue.wrapStringValue("Plain");
      final names = <String, skir.DataValue?>{
        "tag:explicit": plain,
        "tag:null": skir.DataValue.null_,
        "tag:omitted": null,
        "tag:unfilled": skir.DataValue.unfilled,
      };
      final document = graph.document.copyWith(
        entries: {
          for (final MapEntry(key: id, value: entry)
              in graph.document.entries.entries)
            if (names.containsKey(id.value))
              id: skir.AuthoringResource(
                id: id,
                content: skir.AuthoringRecord(
                  types: const [],
                  configuration: entry.content.configuration,
                  fields: [
                    if (names[id.value] case final name?)
                      skir.FieldValue(name: "name", value: name),
                    ...entry.content.fields.where(
                      (field) => field.name != "name",
                    ),
                  ],
                ),
              ),
        },
      );
      final name = inputExpression(TagGraph.rowBinding, field: "name");
      Map<String, PortableCollectionRowProjection> project({
        required bool keyedByName,
        Set<skir.ResourceId>? among,
      }) {
        final dependencies = graph.material.dependencies;
        final definition = dependencies.collections.single.toMutable()
          ..selectability = portableCall("value.equals", [
            name,
            textLiteral("Plain"),
          ]);
        if (keyedByName) definition.key = name;
        final projection = graph.host.projectCollection(
          "tags",
          among: among,
          material:
              (graph.material.toMutable()
                    ..dependencies =
                        (dependencies.toMutable()
                              ..collections = [definition.toFrozen()])
                            .toFrozen())
                  .toFrozen(),
          context: PortableInvocationContext(
            bindings: const {},
            catalogGeneration: document.generation,
            queries: PortableExpressionQueries(
              catalog: document.catalog,
              authored: document,
            ),
          ),
        );
        expect(projection.problem, isNull);
        return {for (final row in projection.rows) row.resource.value: row};
      }

      final rows = project(keyedByName: false);
      expect(rows["tag:omitted"]!.row, rows["tag:explicit"]!.row);
      expect(
        {
          for (final MapEntry(:key, :value) in rows.entries)
            key: (value.row.authoredField("name"), value.selectable),
        },
        {
          "tag:explicit": (plain, true),
          "tag:null": (skir.DataValue.null_, false),
          "tag:omitted": (plain, true),
          "tag:unfilled": (skir.DataValue.unfilled, false),
        },
      );
      final keyed = project(
        keyedByName: true,
        among: {skir.ResourceId(value: "tag:omitted")},
      );
      expect(keyed["tag:omitted"]!.key, plain);
    },
  );

  test("planning a link to some targets looks up only those, in their "
      "order", () {
    final fixture = LinkChoicesFixture();
    final plans = _KeyedReads(fixture.draft.toDocument()).linkPlans(
      catalog: fixture.catalog,
      source: fixture.source,
      among: [
        fixture.existingTarget,
        skir.ResourceId(value: "resource:gone"),
        fixture.emptyTarget,
      ],
    ) as PortableLinkPlanReady;

    expect(plans.plans.single.targets.map((target) => target.resource), [
      fixture.existingTarget,
      fixture.emptyTarget,
    ]);
  });
}

/// A document that answers for one resource at a time and fails when it is read
/// as a whole.
final class _KeyedReads implements PortableAuthoringView {
  const _KeyedReads(this._document);

  final AuthoringDocument _document;

  @override
  skir.CatalogGeneration get generation => _document.generation;

  @override
  Map<skir.ResourceId, skir.AuthoringRecord> get resources =>
      throw TestFailure("The whole document was read");

  @override
  List<skir.LinkProjection> get links => _document.links;

  @override
  skir.AuthoringRecord? resource(skir.ResourceId id) => _document.resource(id);

  @override
  PortablePathResult<skir.DataValue> read(skir.ValueLocation location) =>
      _document.read(location);

  @override
  skir.DataValue defaultValue(skir.TypeUse? type) =>
      _document.defaultValue(type);
}

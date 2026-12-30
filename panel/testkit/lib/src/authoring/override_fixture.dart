import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/src/authoring/application/catalog_fixtures.dart";
import "package:typewriter_testkit/src/authoring/document_builder.dart";
import "package:typewriter_testkit/src/authoring/formula_fixture.dart";
import "package:typewriter_testkit/src/shared/editors/catalog_fixture.dart";
import "package:typewriter_testkit/src/shared/editors/presentation/compiled_sdk_control_fixture.dart";
import "package:typewriter_testkit/src/shared/editors/presentation_builders.dart";
import "package:typewriter_testkit/src/shared/portable/presentation_catalog.dart";
import "package:typewriter_testkit/src/shared/portable/values.dart";

/// An override of a variable that keeps [fields] apart for each of its [keys],
/// or one value when it has none.
///
/// ```dart
/// final faction = OverrideFixture(
///   keys: {"name": rewardAmountType},
///   fields: ["war_points", "bank"],
/// );
/// ```
final class OverrideFixture {
  OverrideFixture({this.keys = const {}, this.fields = const [], this.book});

  /// The type of each key of the variable, by its name.
  final Map<String, skir.TypeUse> keys;
  final List<String> fields;

  /// The title of the reusable book the variable is in, or null for none. The
  /// override is always outside of it.
  final String? book;

  final entry = skir.ResourceId(value: "entry:override");
  final variable = skir.ResourceId(value: "entry:variable");
  final bookId = skir.ResourceId(value: "book:reusable");

  /// What a line of the override remembers the key called [name] by.
  skir.ItemId keyId(String name) => skir.ItemId(value: "key:$name");

  /// What the override remembers the field called [name] by.
  String fieldId(String name) => "field:$name";

  late final CheckedEditorCatalog catalog = _catalog();

  late final AuthoringDocument document = authoredDoc(
    [
      if (book case final title?)
        authoredRecord(bookId, {
          "title": textValue(title),
          "reuse": namedRecordOf(typeUse("Reusable"), const {}),
        }, type: typeUse("Book")),
      authoredRecord(entry, {
        "variable": typedValue(
          "VariableRef",
          skir.DataValue.createLink(
            endpoint: skir.EndpointId(value: "override.variable"),
            target: skir.LinkTarget(
              resource: variable,
              opposite: null,
              inlet: null,
            ),
          ),
        ),
        "field": textValue(""),
        "keys": typedValue(
          "Values",
          skir.DataValue.createListValue(items: const []),
        ),
      }, type: typeUse("Override")),
      authoredRecord(variable, {
        "keys": typedValue(
          "Inputs",
          skir.DataValue.createListValue(
            items: [
              for (final MapEntry(key: name, value: type) in keys.entries)
                skir.ListItem(
                  id: keyId(name),
                  value: namedRecordOf(
                    skir.NamedTypeUse(
                      definition: parameterDefinition,
                      arguments: const [],
                    ),
                    {
                      "name": textValue(name),
                      "type": skir.DataValue.wrapTypeUse(type),
                    },
                  ),
                ),
            ],
          ),
        ),
        "holds": fields.isEmpty
            ? namedRecordOf(typeUse("One"), const {})
            : namedRecordOf(typeUse("Fields"), {
                "fields": typedValue(
                  "FieldList",
                  skir.DataValue.createListValue(
                    items: [
                      for (final name in fields)
                        skir.ListItem(
                          id: skir.ItemId(value: fieldId(name)),
                          value: namedRecordOf(typeUse("Field"), {
                            "name": textValue(name),
                          }),
                        ),
                    ],
                  ),
                ),
              }),
      }, type: typeUse("Variable")),
    ],
    links: [
      if (book != null)
        skir.LinkProjection(
          contract: skir.RelationId(value: "book.variables"),
          first: bookId,
          inlet: null,
          second: variable,
          firstLocation: null,
          secondLocation: editorRootPath.field("book"),
        ),
      skir.LinkProjection(
        contract: skir.RelationId(value: "overrides"),
        first: entry,
        inlet: null,
        second: variable,
        firstLocation: editorRootPath.field("variable"),
        secondLocation: null,
      ),
    ],
    catalog: catalog,
  ).document;

  CheckedEditorCatalog _catalog() {
    final inspector = inspectorDescriptor(
      "override.inspector",
      typeUse("Override").definition,
    );
    return CheckedEditorCatalog(
      (authoredCatalog(
              [
                ...formulaTypes,
                declaredRecord(
                  "Override",
                  fields: {
                    "variable": "VariableRef",
                    "field": skir.ScalarKind.text,
                    "keys": "Values",
                  },
                ),
                declaredLink(
                  "VariableRef",
                  endpoint: "override.variable",
                  target: "Variable",
                ),
                declaredRecord(
                  "Variable",
                  fields: {
                    "keys": "Inputs",
                    "holds": "Holds",
                    "book": skir.ScalarKind.text,
                  },
                ),
                declaredRecord("Book", fields: {"title": skir.ScalarKind.text}),
                declaredRecord("Holds", open: true),
                declaredRecord("One", parents: ["Holds"]),
                declaredRecord(
                  "Fields",
                  fields: {"fields": "FieldList"},
                  parents: ["Holds"],
                ),
                declaredCollection("FieldList", "Field"),
                declaredRecord("Field", fields: {"name": skir.ScalarKind.text}),
                declaredCollection("Inputs", parameterDefinition),
                declaredRecord(
                  parameterDefinition,
                  fields: {
                    "name": skir.ScalarKind.text,
                    "type": skir.ScalarKind.type,
                  },
                ),
                declaredCollection("Values", "FilledInput"),
                declaredRecord(
                  "FilledInput",
                  fields: {"input": skir.ScalarKind.text},
                  open: true,
                ),
                inputValueType,
                declaredRecord("List", parameters: {"T": []}),
              ],
              relations: [
                declaredRelation(
                  "book.variables",
                  endpointOf(
                    "book.variables",
                    "Book",
                    onDelete: skir.RelationDeletePolicy.cascade,
                  ),
                  endpointOf(
                    "variable.book",
                    "Variable",
                    cardinality: skir.EndpointCardinality.many,
                  ),
                  families: [skir.resourceOwnershipFamily],
                ),
                declaredRelation(
                  "overrides",
                  endpointOf("override.variable", "Override"),
                  endpointOf(
                    "variable.overrides",
                    "Variable",
                    cardinality: skir.EndpointCardinality.many,
                  ),
                ),
              ],
              endpoints: [
                endpointBinding(
                  "override.variable",
                  resource: "Override",
                  path: ["variable"],
                  target: "Variable",
                ),
              ],
            ).snapshot.toMutable()
            ..chainInputs = skir.ChainInputs(
              lists: const [],
              fixed: const [],
              links: const [],
              value: inputValueDefinition,
            )
            ..reuse = skir.ReuseTypes(
              setting: skir.TypeField(
                definition: testTypeId("Book"),
                field: "reuse",
              ),
              reusable: testTypeId("Reusable"),
              use: skir.TypeField.defaultInstance,
              point: skir.TypeField.defaultInstance,
              inlet: skir.TypeField.defaultInstance,
              outlet: skir.TypeField.defaultInstance,
              used: testTypeId("UsedBook"),
              inUse: "InUse",
              ofUse: "of use",
            )
            ..resourceDisplays = compiledSdkControlCatalog.resourceDisplays
            ..presentations = [inspector]
            ..presentationMaterials = [
              inspectorMaterial(inspector, [
                presentationSlot("override.target", overrideTargetSlot),
              ]),
            ])
          .toFrozen(),
    );
  }
}

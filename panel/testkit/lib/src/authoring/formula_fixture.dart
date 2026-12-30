import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/src/authoring/application/catalog_fixtures.dart";
import "package:typewriter_testkit/src/authoring/document_builder.dart";
import "package:typewriter_testkit/src/doubles/realm_library.dart";
import "package:typewriter_testkit/src/shared/editors/presentation_builders.dart";
import "package:typewriter_testkit/src/shared/portable/presentation_catalog.dart";
import "package:typewriter_testkit/src/shared/portable/values.dart";

/// The published types a value that can be computed needs: `Var` with its two
/// cases, and the `Formula` a computed one holds.
List<skir.PublishedType> get formulaTypes => [
  declaredRecord(
    skir.varDefinition,
    parameters: _varParameters,
    cases: [
      for (final id in [skir.varValueCase, skir.varComputedCase])
        _applied(id, to: skir.varDefinition),
    ],
  ),
  declaredRecord(
    skir.varValueCase,
    parameters: _varParameters,
    parents: [_applied(skir.varDefinition, to: skir.varValueCase)],
    fields: {"value": _parameter(skir.varValueCase, 0)},
  ),
  declaredRecord(
    skir.varComputedCase,
    parameters: _varParameters,
    parents: [_applied(skir.varDefinition, to: skir.varComputedCase)],
    fields: {"formula": skir.formulaUse.definition},
  ),
  declaredRecord(
    skir.formulaUse.definition,
    fields: {"source": skir.ScalarKind.text},
  ),
];

/// What a link stores for one input. Its type argument is the type of the input.
final inputValueDefinition = _engineType("8c0f3c2577774928835394a385d945b5");

/// The record an entry stores each of its inputs as.
final parameterDefinition = _engineType("c00e8cbbf29a47a6b271d281a2ea8249");

/// The record a chain stores each of its links as.
final chainLinkDefinition = _engineType("01a2c5d83f107b648e219d4b7c60aa11");

skir.TypeDefinitionId _engineType(String id) => skir.TypeDefinitionId(
  typeId: skir.TypeId.createDeclared(value: id),
  revision: 1,
);

/// The type of what a link fills in for an input of the type `T`, as a
/// [chainVar] of `T`.
skir.PublishedType get inputValueType {
  final type = _parameter(inputValueDefinition, 0);
  return declaredRecord(
    inputValueDefinition,
    parameters: const {"T": []},
    parents: ["FilledInput"],
    fields: {
      "input": skir.ScalarKind.text,
      "value": skir.TypeTemplate.createNamed(
        definition: skir.varDefinition,
        arguments: [
          type,
          skir.TypeTemplate.createFunction(
            context: [
              skir.FunctionParameterTemplate(
                name: "chain",
                type: int32Template,
              ),
            ],
            parameters: const [],
            result: type,
          ),
        ],
      ),
    },
  );
}

/// The `Var` of [type] whose formulas read the whole number `chain`.
skir.NamedTypeUse chainVar(skir.TypeUse type) => type.varReading([
  skir.FunctionParameterUse(
    name: "chain",
    type: skir.TypeUse.wrapScalar(
      skir.ScalarKind.createInteger(width: skir.IntegerWidth.signedThirtyTwo),
    ),
  ),
]);

/// [value] as the plain form of [chainVar] of [type].
skir.DataValue plainChainVar(skir.TypeUse type, skir.DataValue value) =>
    namedRecordOf(
      skir.NamedTypeUse(
        definition: skir.varValueCase,
        arguments: chainVar(type).arguments,
      ),
      {"value": value},
    );

/// The formula [source] in the place of a [type], reading what [chainVar]
/// does, with the stored [references] it names when given.
skir.DataValue chainFormula(
  skir.TypeUse type,
  String source, {
  skir.DataValue? references,
}) => namedRecordOf(
  skir.NamedTypeUse(
    definition: skir.varComputedCase,
    arguments: chainVar(type).arguments,
  ),
  {
    "formula": namedRecordOf(skir.formulaUse, {
      "source": textValue(source),
      "references": ?references,
    }),
  },
);

/// The item of [formulaReferences] for the name that starts at [start].
skir.ItemId formulaReferenceId(int start, {String? key}) =>
    skir.ItemId(value: "${key ?? "reference"}:$start");

/// The references a formula stores: what each place of its source, from start
/// up to end, names, or null where a delete took it. An [output] is what every
/// one of them gives a chain, and a [key] the one that every one of them fills in
/// for the variable at its place.
skir.DataValue formulaReferences(
  Map<(int, int), String?> targets, {
  String? output,
  String? key,
}) => skir.DataValue.createListValue(
  items: [
    for (final MapEntry(key: (start, end), value: target) in targets.entries)
      skir.ListItem(
        id: formulaReferenceId(start, key: key),
        value: _record({
          "at": _record({
            "start": skir.DataValue.wrapInteger("$start"),
            "end": skir.DataValue.wrapInteger("$end"),
          }),
          "target": target == null
              ? skir.DataValue.unfilled
              : skir.DataValue.createLink(
                  endpoint: skir.EndpointId(value: "references"),
                  target: skir.LinkTarget(
                    resource: skir.ResourceId(value: target),
                    opposite: null,
                    inlet: null,
                  ),
                ),
          "output": output == null ? skir.DataValue.null_ : textValue(output),
          "key": key == null ? skir.DataValue.null_ : textValue(key),
        }),
      ),
  ],
);

/// What [formula] states its creator left alone, as places of its text with
/// what they name, or null when it states nothing.
Map<(int, int), String?>? statedNames(skir.DataValue formula) {
  final names = <(int, int), String?>{
    for (final item
        in formula.authoredField("references")?.authoredItems ??
            const <skir.ListItem>[])
      _placeOf(item.value): item.value
          .authoredField("target")
          ?.authoredLink
          ?.target
          .resource
          .value,
  };
  if (!names.containsKey((0, 0))) return null;
  return names..remove((0, 0));
}

(int, int) _placeOf(skir.DataValue reference) {
  final at = reference.authoredField("at");
  return (
    at!.authoredField("start")!.authoredInteger!.toInt(),
    at.authoredField("end")!.authoredInteger!.toInt(),
  );
}

skir.DataValue _record(Map<String, skir.DataValue> fields) =>
    skir.DataValue.createRecord(
      fields: [
        for (final MapEntry(:key, :value) in fields.entries)
          skir.FieldValue(name: key, value: value),
      ],
    );

/// The type of what the `amount` of a [computedReward] is.
final rewardAmountType = skir.TypeUse.wrapScalar(
  skir.ScalarKind.createFloat(width: skir.FloatWidth.sixtyFour),
);

/// A saved `reward` whose `amount` is computed by [source], with the stored
/// [references] of its names when given, and which its inspector can edit.
AuthoringDocument computedReward(String source, {skir.DataValue? references}) {
  final reward = typeUse("Reward");
  final descriptor = inspectorDescriptor("reward", reward.definition);
  final types = [
    ...formulaTypes,
    declaredRecord(
      "Reward",
      fields: {
        "amount": skir.TypeUse.wrapNamed(chainVar(rewardAmountType))
            .portableTemplate,
      },
    ),
  ];
  final catalog = CheckedEditorCatalog(
    (authoredCatalog(
            types,
            generation: realmDocument().generation.value,
          ).snapshot.toMutable()
          ..presentations = [descriptor]
          ..presentationMaterials = [
            inspectorMaterial(descriptor, [
              presentationNode(
                "remaining",
                skir.PresentationElement.wrapRemainingFields(
                  skir.RemainingFieldsElement.defaultInstance,
                ),
              ),
            ]),
          ])
        .toFrozen(),
  );
  return authoredDoc([
    authoredRecord("reward", {
      "amount": chainFormula(rewardAmountType, source, references: references),
    }, type: reward),
  ], catalog: catalog).document;
}

/// The type of the `spot` of a [computedTeleport].
final teleportSpotType = skir.TypeUse.wrapNamed(typeUse("Spot"));

/// A teleport of a plain `speed` to a `Var` spot, holding [yaw] and [turns],
/// under a `condition` that is a function nobody wrote yet.
AuthoringDocument computedTeleport({
  skir.DataValue? yaw,
  List<skir.ListItem> turns = const [],
}) {
  final teleport = typeUse("Teleport");
  final descriptor = inspectorDescriptor("teleport", teleport.definition);
  final types = [
    ...formulaTypes,
    declaredCollection("Turns", rewardAmountType.portableTemplate),
    declaredRecord(
      "Spot",
      fields: {"yaw": rewardAmountType.portableTemplate, "turns": "Turns"},
    ),
    declaredRecord(
      "Teleport",
      fields: {
        "speed": rewardAmountType.portableTemplate,
        "spot": skir.TypeUse.wrapNamed(chainVar(teleportSpotType))
            .portableTemplate,
        "condition": skir.TypeUse.createFunction(
          context: const [],
          parameters: [
            skir.FunctionParameterUse(name: "yaw", type: rewardAmountType),
          ],
          result: skir.TypeUse.wrapScalar(skir.ScalarKind.boolean),
        ).portableTemplate,
      },
    ),
  ];
  // A finding shows only when it was checked against this same catalog.
  final generation = realmDocument().generation.value;
  final catalog = CheckedEditorCatalog(
    (authoredCatalog(types, generation: generation).snapshot.toMutable()
          ..presentations = [descriptor]
          ..presentationMaterials = [
            inspectorMaterial(descriptor, [
              presentationNode(
                "remaining",
                skir.PresentationElement.wrapRemainingFields(
                  skir.RemainingFieldsElement.defaultInstance,
                ),
              ),
            ]),
          ])
        .toFrozen(),
  );
  return authoredDoc([
    authoredRecord("teleport", {
      "speed": skir.DataValue.wrapFloat(1),
      "condition": skir.DataValue.unfilled,
      "spot": plainChainVar(
        teleportSpotType,
        namedRecordOf(typeUse("Spot"), {
          "yaw": yaw ?? skir.DataValue.wrapFloat(90),
          "turns": skir.DataValue.createNamed(
            actualType: typeUse("Turns"),
            payload: skir.DataValue.createListValue(items: turns),
          ),
        }),
      ),
    }, type: teleport),
  ], catalog: catalog).document;
}

const _varParameters = <String, List<Object>>{"T": [], "F": []};

skir.TypeTemplate _parameter(skir.TypeDefinitionId owner, int index) =>
    skir.TypeTemplate.wrapParameter(
      skir.ParameterKey(owner: owner, index: index),
    );

/// [id] applied to the parameters of [to].
skir.NamedTypeTemplate _applied(
  skir.TypeDefinitionId id, {
  required skir.TypeDefinitionId to,
}) => skir.NamedTypeTemplate(
  definition: id,
  arguments: [for (var index = 0; index < 2; index++) _parameter(to, index)],
);

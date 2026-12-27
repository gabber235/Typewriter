import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "link_inputs.freezed.dart";

/// The record an entry stores each of its inputs as. Its id is that of
/// `EntryInput` in the engine.
final entryInputDefinition = skir.TypeDefinitionId(
  typeId: skir.TypeId.createDeclared(value: "c00e8cbbf29a47a6b271d281a2ea8249"),
  revision: 1,
);

/// What a link stores for one input. Its id is that of `InputValue` in the
/// engine, and its type argument is the type of the input.
final inputValueDefinition = skir.TypeDefinitionId(
  typeId: skir.TypeId.createDeclared(value: "8c0f3c2577774928835394a385d945b5"),
  revision: 1,
);

/// The field of a link that lists what it fills in.
const linkValuesField = "values";

/// A value every link into an entry fills in.
@freezed
abstract class EntryInput with _$EntryInput {
  const factory EntryInput({
    /// What links and formulas remember it by, which stays when it is renamed.
    required String key,
    required String name,

    /// Null until the creator chose one.
    required skir.TypeUse? type,
  }) = _EntryInput;

  const EntryInput._();

  /// Whether a chain can not go on without it.
  bool get needed => type != null && type is! skir.TypeUse_nullableWrapper;
}

/// What a link stores for [input], or that it stores nothing for it yet.
@freezed
abstract class LinkInput with _$LinkInput {
  const factory LinkInput({
    /// Null for a value whose input is gone.
    required EntryInput? input,

    /// The item of the link that holds the value, or null when there is none.
    required skir.ItemId? item,
  }) = _LinkInput;
}

extension LinkInputs on AuthoringDocument {
  /// What every link into [entry] fills in, in the order of the entry.
  List<EntryInput> inputsOf(skir.ResourceId entry) => [
    for (final field in resource(entry)?.fields ?? const <skir.FieldValue>[])
      for (final item in field.value.authoredItems ?? const <skir.ListItem>[])
        if (item.value.authoredActualType?.definition == entryInputDefinition)
          EntryInput(
            key: item.id.value,
            name: item.value.authoredField("name")?.authoredString ?? "",
            type: switch (item.value.authoredField("type")?.authoredPayload) {
              skir.DataValue_typeUseWrapper(:final value) => value,
              _ => null,
            },
          ),
  ];

  /// What the link stored at [link] fills in and leaves open, in the order of
  /// what it leads to. Values for inputs that are gone come last.
  List<LinkInput> linkInputsAt(skir.ValueLocation link) {
    final record = switch (read(link)) {
      PortablePathValue(:final value) => value,
      PortablePathUnavailable() => null,
    };
    final target = record?.authoredField("to")?.authoredLink?.target.resource;
    final inputs = target == null ? const <EntryInput>[] : inputsOf(target);
    final filled = [
      ...?record?.authoredField(linkValuesField)?.authoredItems,
    ].groupListsBy((item) => item.value.authoredField("input")?.authoredString);
    return [
      for (final input in inputs)
        ...switch (filled.remove(input.key)) {
          final items? => [
            for (final item in items) LinkInput(input: input, item: item.id),
          ],
          null => [LinkInput(input: input, item: null)],
        },
      for (final items in filled.values)
        for (final item in items) LinkInput(input: null, item: item.id),
    ];
  }
}

extension LinkInputEdits on RealmEditingBinding {
  /// Gives the link stored at [link] a value for [input], which starts as the
  /// Realm prepares a value of that type.
  Future<EditStageResult> fillIn(
    skir.ValueLocation link,
    EntryInput input, {
    required Future<skir.PreparedValue> Function(
      skir.ValuePreparationRequest request,
    )
    prepareValue,
  }) {
    final values = link.linkValues;
    final request = skir.ValuePreparationRequest(
      catalog: document.generation,
      target: skir.PreparationTarget.wrapRecord(
        selectionOfUse(
          skir.NamedTypeUse(
            definition: inputValueDefinition,
            arguments: [?input.type],
          ),
        ),
      ),
      suppliedValue: skir.DataValue.createRecord(
        fields: [
          skir.FieldValue(
            name: "input",
            value: skir.DataValue.wrapStringValue(input.key),
          ),
        ],
      ),
    );
    return prepare(
      label: "Fill in ${input.name}",
      from: document,
      apply: (edit) async {
        edit.expect(values);
        final prepared = await prepareValue(request);
        final last = switch (edit.read(values)) {
          PortablePathValue(:final value) =>
            value.authoredItems?.lastOrNull?.id,
          PortablePathUnavailable() => null,
        };
        edit.insertPrepared(
          values,
          last,
          skir.ItemId(value: input.key),
          request,
          prepared,
        );
      },
    );
  }

  /// Takes the value [item] holds from the link stored at [link].
  EditStageResult clearInput(skir.ValueLocation link, skir.ItemId item) => edit(
    label: "Clear link value",
    apply: (edit) => edit.remove(link.linkValues, item),
  );
}

extension on skir.ValueLocation {
  skir.ValueLocation get linkValues =>
      skir.ValueLocation(resource: resource, path: path.field(linkValuesField));
}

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

/// A link into an entry, with what it fills in there.
@freezed
abstract class IncomingLink with _$IncomingLink {
  const factory IncomingLink({
    required StoredLink link,

    /// Where the link is stored whole.
    required skir.ValueLocation record,
    required List<LinkInput> inputs,
  }) = _IncomingLink;

  const IncomingLink._();

  /// Where the link stores its value [item].
  skir.ValueLocation valueAt(skir.ItemId item) => skir.ValueLocation(
    resource: record.resource,
    path: skir.ValuePath(
      segments: [
        ...record.linkValues.path.segments,
        skir.PathSegment.createItem(id: item),
      ],
    ),
  );
}

extension LinkInputs on AuthoringDocument {
  /// The links of chains into [entry] and what each fills in.
  List<IncomingLink> linksInto(skir.ResourceId entry) => [
    for (final link in storedLinksTo(entry))
      if (chainRecordOf(link.location) case final record?)
        IncomingLink(link: link, record: record, inputs: linkInputsAt(record)),
  ];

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

  /// Gives each link in [open], which fills in nothing for [input] yet, the
  /// value [from] is.
  ///
  /// A formula goes along as the text its creator reads now. Its names bind anew
  /// on each link, since what a chain brings differs from link to link.
  Future<EditStageResult> fillDown(
    skir.ValueLocation from,
    EntryInput input, {
    required List<IncomingLink> open,
    required Future<skir.DisplayFormulaResponse> Function(
      skir.DisplayFormulaRequest request,
    )
    display,
  }) => prepare(
    label: "Fill down ${input.name}",
    from: document,
    apply: (edit) async {
      edit.observeExpressionReads([from]);
      final value = await _copyOf(from, edit, display);
      for (final link in open) {
        final values = link.record.linkValues;
        final last = switch (edit.expect(values)) {
          PortablePathValue(:final value) =>
            value.authoredItems?.lastOrNull?.id,
          PortablePathUnavailable() => null,
        };
        final filled = edit.insert(
          values,
          last,
          skir.ListItem(
            id: skir.ItemId(value: input.key),
            value: value,
          ),
        );
        if (filled case PortablePathUnavailable(:final message)) {
          throw EditPreparationFailure(message);
        }
      }
    },
  );

  /// What the link value at [from] is on another link.
  Future<skir.DataValue> _copyOf(
    skir.ValueLocation from,
    AuthoringEdit edit,
    Future<skir.DisplayFormulaResponse> Function(
      skir.DisplayFormulaRequest request,
    )
    display,
  ) async {
    final value = switch (edit.read(from)) {
      PortablePathValue(:final value) => value,
      PortablePathUnavailable(:final message) => throw EditPreparationFailure(
        message,
      ),
    };
    final path = editorRootPath.field("value").field("formula");
    final formula = switch (value.readAt(path)) {
      PortablePathValue(:final value)
          when value.authoredActualType?.definition ==
              skir.formulaUse.definition =>
        value,
      _ => null,
    };
    if (formula == null) return value;
    final shown = await displayRealmFormula(
      editing: workspace,
      display: display,
      at: skir.ValueLocation(
        resource: from.resource,
        path: skir.ValuePath(
          segments: [...from.path.segments, ...path.segments],
        ),
      ),
    );
    if (shown == null) {
      throw const EditPreparationFailure("The realm changed. Fill down again.");
    }
    return switch (value.replaceAt(path, unboundFormula(formula, shown.text))) {
      PortablePathValue(:final value) => value,
      PortablePathUnavailable(:final message) => throw EditPreparationFailure(
        message,
      ),
    };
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

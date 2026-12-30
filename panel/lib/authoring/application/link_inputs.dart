import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "link_inputs.freezed.dart";

extension ChainInputCatalog on CheckedEditorCatalog {
  /// The field of the link stored as [record] that lists what it fills in, or
  /// null when that is no link of a chain.
  String? filledFieldOf(skir.DataValue record) {
    final type = record.authoredActualType?.definition;
    return snapshot.chainInputs.links
        .firstWhereOrNull((link) => link.definition == type)
        ?.field;
  }
}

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

    /// Where it lists what it fills in.
    required skir.ValueLocation values,
    required List<LinkInput> inputs,
  }) = _IncomingLink;

  const IncomingLink._();

  /// Where the link stores its value [item].
  skir.ValueLocation valueAt(skir.ItemId item) => skir.ValueLocation(
    resource: values.resource,
    path: skir.ValuePath(
      segments: [
        ...values.path.segments,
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
        if (filledListOf(record) case final values?)
          IncomingLink(
            link: link,
            record: record,
            values: values,
            inputs: linkInputsAt(record),
          ),
  ];

  /// Where the link stored at [link] lists what it fills in, or null when there
  /// is no link of a chain.
  skir.ValueLocation? filledListOf(skir.ValueLocation link) => switch (read(
    link,
  )) {
    PortablePathValue(:final value) => switch (catalog.filledFieldOf(value)) {
      final field? => skir.ValueLocation(
        resource: link.resource,
        path: link.path.field(field),
      ),
      null => null,
    },
    PortablePathUnavailable() => null,
  };

  /// What every link into [entry] fills in: first what the entry has because of
  /// what runs it, then what its creator asks for, in the order of the entry.
  List<EntryInput> inputsOf(skir.ResourceId entry) {
    final record = resource(entry);
    if (record == null) return const [];
    final declared = catalog.snapshot.chainInputs;
    bool has(skir.TypeDefinitionId type) =>
        catalog.isNominalSubtype(record.configuration.definition, type);
    return [
      for (final input in declared.fixed)
        if (has(input.definition))
          EntryInput(key: input.name, name: input.name, type: input.type),
      for (final list in declared.lists)
        if (has(list.definition))
          ...declaredInputs(record.authoredField(list.field)),
    ];
  }

  /// What the link stored at [link] fills in and leaves open, in the order of
  /// what it leads to. Values for inputs that are gone come last.
  List<LinkInput> linkInputsAt(skir.ValueLocation link) {
    final record = switch (read(link)) {
      PortablePathValue(:final value) => value,
      PortablePathUnavailable() => null,
    };
    final list = record == null ? null : catalog.filledFieldOf(record);
    if (record == null || list == null) return const [];
    final target = record.authoredField("to")?.authoredLink?.target;
    final end = switch (target) {
      null => null,
      skir.LinkTarget(:final inlet?) => behindInlet(inlet, catalog),
      _ => target.resource,
    };
    return filledInputs(
      end == null ? const [] : inputsOf(end),
      record.authoredField(list),
      current: inputsThrough(target?.inlet, catalog),
    );
  }
}

/// The inputs a creator listed in [list], such as those of an entry or the keys
/// of a variable.
List<EntryInput> declaredInputs(skir.DataValue? list) => [
  for (final item in list?.authoredItems ?? const <skir.ListItem>[])
    EntryInput(
      key: item.id.value,
      name: item.value.authoredField("name")?.authoredString ?? "",
      type: switch (item.value.authoredField("type")?.authoredPayload) {
        skir.DataValue_typeUseWrapper(:final value) => value,
        _ => null,
      },
    ),
];

/// What [list] fills in and leaves open of [inputs], in their order. Values for
/// inputs that are gone come last. [current] gives the input that a stored one
/// stands for now.
List<LinkInput> filledInputs(
  List<EntryInput> inputs,
  skir.DataValue? list, {
  String Function(String input) current = _asStored,
}) {
  final filled = [...?list?.authoredItems].groupListsBy(
    (item) => switch (item.value.authoredField("input")?.authoredString) {
      final input? => current(input),
      null => null,
    },
  );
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

extension LinkInputEdits on RealmEditingBinding {
  /// Gives the link that lists what it fills in at [values] a value for [input],
  /// which starts as the Realm prepares a value of that type.
  Future<EditStageResult> fillIn(
    skir.ValueLocation values,
    EntryInput input, {
    required Future<skir.PreparedValue> Function(
      skir.ValuePreparationRequest request,
    )
    prepareValue,
  }) {
    final request = skir.ValuePreparationRequest(
      catalog: document.generation,
      target: skir.PreparationTarget.wrapRecord(
        selectionOfUse(
          skir.NamedTypeUse(
            definition: document.catalog.snapshot.chainInputs.value,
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
        final values = link.values;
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

  /// Takes the value [item] holds from what a link fills in at [values].
  EditStageResult clearInput(skir.ValueLocation values, skir.ItemId item) =>
      edit(
        label: "Clear link value",
        apply: (edit) => edit.remove(values, item),
      );
}

String _asStored(String input) => input;

import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "type_use_picker.freezed.dart";

/// A type a person can search for, whole or still to be completed.
@freezed
sealed class TypeUseCandidate with _$TypeUseCandidate {
  const factory TypeUseCandidate.selection(skir.TypeSelection selection) =
      TypeSelectionCandidate;

  const factory TypeUseCandidate.direct(skir.TypeUse type) =
      DirectTypeUseCandidate;
}

/// Asks for any type of [catalog] or [creatorTypes], also one that may have no
/// value. A generic one asks for its type arguments too. Null when the user
/// stops.
Future<skir.TypeUse?> _searchTypeUse(
  BuildContext context, {
  required String title,
  required CheckedEditorCatalog catalog,
  CreatorTypes? creatorTypes,
}) async {
  final candidates = _typeUseSearchCandidates(catalog);
  final selected = await showTypeSearch(
    context,
    searchHint: title,
    candidates: candidates,
    later: creatorTypes?.offered?.call().then(_orNothing),
    entry: (candidate) => candidate._entryIn(catalog, creatorTypes),
  );
  if (selected == null || !context.mounted) return null;
  return selected._complete(
    context,
    title: title,
    catalog: catalog,
    creatorTypes: creatorTypes,
  );
}

extension on TypeUseCandidate {
  TypeSearchEntry _entryIn(
    CheckedEditorCatalog catalog,
    CreatorTypes? creatorTypes,
  ) => switch (this) {
    TypeSelectionCandidate(:final selection) => TypeSearchEntry(
      id: "selection:${typeSelectionSearchId(selection)}",
      label: catalog.typeSelectionName(selection),
      display: catalog.selectionDisplay(selection),
    ),
    DirectTypeUseCandidate(:final type) => TypeSearchEntry(
      id: "use:${_typeUseSearchId(type)}",
      label: catalog.typeUseName(type, nameOf: creatorTypes?.nameOf),
      display: _typeUseDisplay(catalog, type),
      words: type.inWords,
    ),
  };

  /// The type it stands for, or null while it still needs type arguments.
  skir.TypeUse? _typeIn(CheckedEditorCatalog catalog) => switch (this) {
    DirectTypeUseCandidate(:final type) => type,
    TypeSelectionCandidate(:final selection) => switch (catalog.completeUse(
      selection,
    )) {
      final value? => skir.TypeUse.wrapNamed(value),
      null => null,
    },
  };

  /// The type it stands for, after asking for what it still needs.
  Future<skir.TypeUse?> _complete(
    BuildContext context, {
    required String title,
    required CheckedEditorCatalog catalog,
    required CreatorTypes? creatorTypes,
  }) async {
    if (_typeIn(catalog) case final type?) return type;
    final TypeSelectionCandidate(:selection) = this as TypeSelectionCandidate;
    return _composeTypeUse(
      context,
      title: title,
      selection: selection,
      catalog: catalog,
      creatorTypes: creatorTypes,
    );
  }
}

/// Holds a type. A person searches for another one right where it stands, and
/// answers in a dialog what a generic one still needs.
class TypeUseField extends HookWidget {
  const TypeUseField({
    required this.label,
    required this.selected,
    required this.catalog,
    required this.onChosen,
    this.creatorTypes,
    this.placeholder = "Choose",
    super.key,
  });

  /// What is chosen here.
  final String label;
  final skir.TypeUse? selected;
  final CheckedEditorCatalog catalog;
  final CreatorTypes? creatorTypes;
  final String placeholder;

  /// Null while it cannot change.
  final ValueChanged<skir.TypeUse>? onChosen;

  @override
  Widget build(BuildContext context) {
    // They come later. Without them, or when they fail, the others still show.
    final offered = useFuture(
      useMemoized(() async {
        try {
          return await creatorTypes?.offered?.call() ?? const <skir.TypeUse>[];
        } on Object {
          return const <skir.TypeUse>[];
        }
      }, [creatorTypes?.offered == null, catalog]),
    ).data;
    final made = [
      for (final candidate in _orNothing(offered ?? const []))
        _choice(candidate),
    ];
    final choices = useMemoized(
      () {
        final own = _typeUseSearchCandidates(catalog);
        return [
          ...own.map(_choice),
          ...made.whereNot((choice) => own.contains(choice.value)),
        ]..sort((left, right) => left.label.compareTo(right.label));
      },
      // What a creator made can get another name while this stands here.
      [catalog, offered, for (final choice in made) choice.label],
    );
    final chosen = selected;
    final held = chosen == null
        ? null
        : choices
                  .where((choice) => choice.value._typeIn(catalog) == chosen)
                  .firstOrNull ??
              _choice(TypeUseCandidate.direct(chosen));
    return Dropdown<TypeUseCandidate>(
      choices: [if (held != null && !choices.contains(held)) held, ...choices],
      selected: held?.value,
      semanticLabel: label,
      initialization: SelectionInitializationPolicy.explicit,
      look: FieldLook(hint: placeholder),
      onSelected: onChosen == null
          ? null
          : (candidate) async {
              final type = await candidate._complete(
                context,
                title: label,
                catalog: catalog,
                creatorTypes: creatorTypes,
              );
              if (type != null && context.mounted) onChosen!(type);
            },
    );
  }

  Choice<TypeUseCandidate> _choice(TypeUseCandidate candidate) {
    final entry = candidate._entryIn(catalog, creatorTypes);
    return Choice(
      value: candidate,
      label: entry.label,
      note: entry.about.nullIfEmpty,
      icon: switch (entry.words) {
        final words? => Icon(words.icon),
        null => ResourceIcon(
          icon: entry.display?.icon,
          standIn: const Icon(Icons.category_outlined),
        ),
      },
    );
  }
}

/// Each of [types], and the same one that may have no value.
List<TypeUseCandidate> _orNothing(Iterable<skir.TypeUse> types) => [
  for (final type in types) ...[
    TypeUseCandidate.direct(type),
    TypeUseCandidate.direct(skir.TypeUse.createNullable(value: type)),
  ],
];

/// Asks for the type arguments [definition] still needs, right away when it is
/// only one. Null when the user stops.
Future<skir.TypeUse?> showTypeArgumentsPicker(
  BuildContext context, {
  required String title,
  required skir.TypeDefinitionId definition,
  required CheckedEditorCatalog catalog,
  CreatorTypes? creatorTypes,
}) async {
  final selection = catalog.beginSelection(definition);
  final parameters = catalog.published(definition)?.definition.parameters;
  if (parameters?.length != 1) {
    return _composeTypeUse(
      context,
      title: title,
      selection: selection,
      catalog: catalog,
      creatorTypes: creatorTypes,
      nullable: false,
    );
  }
  final argument = await _searchTypeUse(
    context,
    title: title,
    catalog: catalog,
    creatorTypes: creatorTypes,
  );
  if (argument == null || !context.mounted) return null;
  switch (catalog.chooseArgument(selection, 0, argument)) {
    case TypeArgumentAccepted(:final selection):
      return switch (catalog.completeUse(selection)) {
        final complete? => skir.TypeUse.wrapNamed(complete),
        null => null,
      };
    case TypeArgumentRejected(:final message):
      Teller.of(context).problem(message);
      return null;
  }
}

Future<skir.TypeUse?> _composeTypeUse(
  BuildContext context, {
  required String title,
  required skir.TypeSelection selection,
  required CheckedEditorCatalog catalog,
  required CreatorTypes? creatorTypes,
  bool nullable = true,
}) {
  final selectionOperations = SelectionOperationsRoot.of(context);
  return showAdvancedDialog<skir.TypeUse>(
    context: context,
    barrierDismissible: false,
    builder: (context) => SelectionOperationsRoot(
      source: selectionOperations,
      child: _TypeUseCompositionPicker(
        title: title,
        selection: selection,
        catalog: catalog,
        creatorTypes: creatorTypes,
        nullable: nullable,
      ),
    ),
  );
}

List<TypeUseCandidate> _typeUseSearchCandidates(CheckedEditorCatalog catalog) {
  final candidates = <TypeUseCandidate>[];
  for (final published in catalog.snapshot.types) {
    if (published.status != skir.DeclarationStatus.ready) continue;
    // Only the variable that keeps a thing can say its type.
    if (published.definition.id == thingDefinition) continue;
    // A derived parameter is computed by the resource that owns it, and a
    // type use has no owner, so such a generic could never complete here.
    if (published.definition.parameters.any((p) => p.derived)) continue;
    final selection = catalog.beginSelection(published.definition.id);
    if (selection == skir.TypeSelection.defaultInstance) continue;
    candidates.add(TypeUseCandidate.selection(selection));
    if (catalog.completeUse(selection) case final value?) {
      final nullable = skir.TypeUse.createNullable(
        value: skir.TypeUse.wrapNamed(value),
      );
      candidates.add(TypeUseCandidate.direct(nullable));
    }
  }
  for (final scalar in _scalarTypes) {
    for (final type in [
      skir.TypeUse.wrapScalar(scalar),
      if (scalar != skir.ScalarKind.unit)
        skir.TypeUse.createNullable(value: skir.TypeUse.wrapScalar(scalar)),
    ]) {
      candidates.add(TypeUseCandidate.direct(type));
    }
  }
  return List.unmodifiable(candidates);
}

skir.TypeDisplay? _typeUseDisplay(
  CheckedEditorCatalog catalog,
  skir.TypeUse type,
) => switch (type) {
  skir.TypeUse_namedWrapper(:final value) => catalog.typeDisplay(
    value.definition,
  ),
  skir.TypeUse_nullableWrapper(:final value) => _typeUseDisplay(
    catalog,
    value.value,
  ),
  _ => null,
};

final _scalarTypes = <skir.ScalarKind>[
  skir.ScalarKind.unit,
  skir.ScalarKind.boolean,
  skir.ScalarKind.text,
  skir.ScalarKind.bytes,
  skir.ScalarKind.decimal,
  skir.ScalarKind.timestamp,
  skir.ScalarKind.duration,
  for (final width in [
    skir.IntegerWidth.signedEight,
    skir.IntegerWidth.signedSixteen,
    skir.IntegerWidth.signedThirtyTwo,
    skir.IntegerWidth.signedSixtyFour,
    skir.IntegerWidth.unsignedEight,
    skir.IntegerWidth.unsignedSixteen,
    skir.IntegerWidth.unsignedThirtyTwo,
    skir.IntegerWidth.unsignedSixtyFour,
  ])
    skir.ScalarKind.createInteger(width: width),
  skir.ScalarKind.createFloat(width: skir.FloatWidth.thirtyTwo),
  skir.ScalarKind.createFloat(width: skir.FloatWidth.sixtyFour),
];

final class _TypeUseCompositionPicker extends StatefulWidget {
  const _TypeUseCompositionPicker({
    required this.title,
    required this.selection,
    required this.catalog,
    required this.creatorTypes,
    required this.nullable,
  });

  final String title;
  final skir.TypeSelection selection;
  final CheckedEditorCatalog catalog;
  final CreatorTypes? creatorTypes;

  /// Whether the type may also be one that has no value.
  final bool nullable;

  @override
  State<_TypeUseCompositionPicker> createState() =>
      _TypeUseCompositionPickerState();
}

final class _TypeUseCompositionPickerState
    extends State<_TypeUseCompositionPicker> {
  late skir.TypeSelection _selection = widget.selection;
  bool _nullable = false;

  @override
  Widget build(BuildContext context) {
    final selectedDefinition = widget.catalog.selected(_selection);
    final parameters =
        selectedDefinition?.definition.parameters.toList() ?? const [];
    final alone = parameters.where((it) => !it.derived).length == 1;
    final complete = switch (widget.catalog.completeUse(_selection)) {
      final value? =>
        _nullable
            ? skir.TypeUse.createNullable(value: skir.TypeUse.wrapNamed(value))
            : skir.TypeUse.wrapNamed(value),
      null => null,
    };
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.catalog.typeSelectionName(
                  _selection,
                  nameOf: widget.creatorTypes?.nameOf,
                ),
                style: context.theme.textTheme.titleSmall,
              ),
              for (final item in parameters.indexed)
                if (!item.$2.derived)
                  Padding(
                    padding: EdgeInsets.only(top: context.spacing.space3),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: context.spacing.space1,
                      children: [
                        Text(
                          item.$2.inWords(alone: alone),
                          style: context.theme.textTheme.labelMedium,
                        ),
                        TypeUseField(
                          label: item.$2.inWords(alone: alone),
                          selected: _selection.chosenAt(item.$1),
                          catalog: widget.catalog,
                          creatorTypes: widget.creatorTypes,
                          onChosen: (chosen) => _choose(item.$1, chosen),
                        ),
                      ],
                    ),
                  ),
              if (widget.nullable)
                Switch(
                  label: const Text("May be left empty"),
                  value: _nullable,
                  onChanged: (value) => setState(() => _nullable = value),
                ),
            ],
          ),
        ),
      ),
      actions: [
        Button(
          label: "Cancel",
          strength: ButtonStrength.plain,
          onPressed: () => Navigator.of(context).pop(),
        ),
        Button(
          label: "Choose",
          strength: ButtonStrength.solid,
          onPressed: complete == null
              ? null
              : () => Navigator.of(context).pop(complete),
        ),
      ],
    );
  }

  void _choose(int index, skir.TypeUse chosen) {
    switch (widget.catalog.chooseArgument(_selection, index, chosen)) {
      case TypeArgumentAccepted(:final selection):
        setState(() => _selection = selection);
      case TypeArgumentRejected(:final message):
        Teller.of(context).problem(message);
    }
  }
}

extension TypeArguments on CheckedEditorCatalog {
  /// [use] with another type argument at [index], or null when it cannot be.
  skir.TypeUse? withArgument(
    skir.NamedTypeUse use,
    int index,
    skir.TypeUse argument,
  ) {
    var selection = beginSelection(use.definition);
    for (final (at, held) in use.arguments.indexed) {
      switch (chooseArgument(selection, at, at == index ? argument : held)) {
        case TypeArgumentAccepted(selection: final next):
          selection = next;
        case TypeArgumentRejected():
          return null;
      }
    }
    return switch (completeUse(selection)) {
      final complete? => skir.TypeUse.wrapNamed(complete),
      null => null,
    };
  }
}

/// How a type looks and reads that no extension describes.
typedef TypeInWords = ({IconData icon, String about});

extension PlainTypesInWords on skir.TypeUse {
  /// What a creator reads about a plain type, or null for any other.
  TypeInWords? get inWords => switch (this) {
    skir.TypeUse_nullableWrapper(:final value) => value.value.inWords,
    skir.TypeUse_scalarWrapper(:final value) => switch (value) {
      skir.ScalarKind.unit => (
        icon: Icons.block_rounded,
        about: "Holds no value at all",
      ),
      skir.ScalarKind.boolean => (
        icon: Icons.toggle_on_outlined,
        about: "Whether something is so, such as a door that is open",
      ),
      skir.ScalarKind.text => (
        icon: Icons.notes_rounded,
        about: "Words, such as a name or a message",
      ),
      skir.ScalarKind.bytes => (
        icon: Icons.data_array_rounded,
        about: "Data that only an extension can read",
      ),
      skir.ScalarKind.decimal => (
        icon: Icons.payments_outlined,
        about: "A number that never rounds, such as money",
      ),
      skir.ScalarKind.timestamp => (
        icon: Icons.event_rounded,
        about: "A moment, such as when a player joined",
      ),
      skir.ScalarKind.duration => (
        icon: Icons.timer_outlined,
        about: "How long something takes, such as five minutes",
      ),
      skir.ScalarKind_integerWrapper() => (
        icon: Icons.tag_rounded,
        about: "Counts in whole steps, such as coins or kills",
      ),
      skir.ScalarKind_floatWrapper() => (
        icon: Icons.straighten_rounded,
        about: "A number with decimals, such as a distance",
      ),
      _ => null,
    },
    _ => null,
  };
}

/// Tells [selection] apart from every other in a search.
String typeSelectionSearchId(skir.TypeSelection selection) => base64Url
    .encode(skir.TypeSelection.serializer.toBytes(selection))
    .replaceAll("=", "");

String _typeUseSearchId(skir.TypeUse type) =>
    base64Url.encode(skir.TypeUse.serializer.toBytes(type)).replaceAll("=", "");

extension TypeParameterInWords on skir.TypeParameter {
  /// What a creator chooses here. Definitions often name a parameter by one
  /// letter, which tells nobody anything.
  ///
  /// The only choice of a type tells which kind of it this is, so it is called
  /// after what the type is [of], such as an event.
  String inWords({required bool alone, String? of}) => switch (name) {
    _ when alone && of != null && name.length == 1 =>
      "Kind of ${of.toLowerCase()}",
    "K" => "Kind of key",
    "V" => "Kind of value",
    "E" => "Kind of item",
    _ when name.length == 1 =>
      alone ? "Kind of value" : "Kind of value ($name)",
    _ => name.sentenceCase(),
  };
}

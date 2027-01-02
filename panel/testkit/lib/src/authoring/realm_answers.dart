import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// What a Realm answered to a panel at work in one saved content.
///
/// Only the Realm understands formulas and what an operation takes, so a double
/// answers from these. A question about a resource it was not asked of gets the
/// answer of one of the same type; a question it was asked nothing like gets the
/// empty answer.
final class RealmAnswers {
  /// The answers written as [json] about the content of [document].
  factory RealmAnswers.fromJson(String json, AuthoringDocument document) {
    final methods = jsonDecode(json) as Map<String, dynamic>;
    Iterable<(Q, A)> pairs<Q, A>(
      String method,
      skir.Serializer<Q> questions,
      skir.Serializer<A> answers,
    ) sync* {
      for (final [answer, asked] in (methods[method] as List).cast<List>()) {
        final decoded = answers.fromJson(answer);
        for (final question in asked as List) {
          yield (questions.fromJson(question), decoded);
        }
      }
    }

    return RealmAnswers._(
      document,
      completions: () => {
        for (final (question, answer) in pairs(
          "CompleteFormula",
          skir.CompleteFormulaRequest.serializer,
          skir.CompleteFormulaResponse.serializer,
        ))
          if (answer case skir.CompleteFormulaResponse_completionsWrapper(
            :final value,
          ))
            (question.at, question.source): value.items.toList(),
      },
      displays: {
        for (final (question, answer) in pairs(
          "DisplayFormula",
          skir.DisplayFormulaRequest.serializer,
          skir.DisplayFormulaResponse.serializer,
        ))
          question.at: answer,
      },
      explanations: {
        for (final (question, answer) in pairs(
          "ExplainFormula",
          skir.ExplainFormulaRequest.serializer,
          skir.ExplainFormulaResponse.serializer,
        ))
          (question.at, question.source): answer,
      },
      operations: {
        for (final (question, answer) in pairs(
          "ResolveResourceOperations",
          skir.ResolveResourceOperationsRequest.serializer,
          skir.ResolveResourceOperationsResult.serializer,
        ))
          if (answer case skir.ResolveResourceOperationsResult_resolvedWrapper(
            :final value,
          ))
            question.invocation.targets.single: {
              for (final operation in value.operations)
                operation.definition.id: operation.availability,
            },
      },
      drops: {
        for (final (question, answer) in pairs(
          "ResolveDropCandidates",
          skir.ResolveDropCandidatesRequest.serializer,
          skir.ResolveDropCandidatesResult.serializer,
        ))
          if (answer case skir.ResolveDropCandidatesResult_resolvedWrapper(
            :final value,
          ))
            question.invocation.targets.single: {
              for (final candidates in value)
                candidates.operation: candidates.destinations.toSet(),
            },
      },
      types: {
        for (final (question, answer) in pairs(
          "ResolveContentTypes",
          skir.ResolveContentTypesRequest.serializer,
          skir.ResolveContentTypesResponse.serializer,
        ))
          if (answer case skir.ResolveContentTypesResponse_resolvedWrapper(
            :final value,
          ))
            question.resources.single: value.types.toList(),
      },
      shared: {
        for (final (question, answer) in pairs(
          "InspectResource",
          skir.InspectResourceRequest.serializer,
          skir.InspectResourceResult.serializer,
        ))
          if (answer case skir.InspectResourceResult_resolvedWrapper(
            :final value,
          ))
            question.subject: value.sections.toList(),
      },
    );
  }

  RealmAnswers._(
    this._asked, {
    required this._completions,
    required this._displays,
    required this._explanations,
    required this._operations,
    required this.drops,
    required this._types,
    required this._shared,
  });

  /// The content the Realm was asked about.
  final AuthoringDocument _asked;

  /// There are thousands, so they are read when someone first types a formula.
  final Map<(skir.ValueLocation, String), List<skir.FormulaCompletion>>
  Function()
  _completions;
  late final _completed = _completions();
  final Map<skir.ValueLocation, skir.DisplayFormulaResponse> _displays;
  final Map<(skir.ValueLocation, String), skir.ExplainFormulaResponse>
  _explanations;
  final Map<
    skir.ResourceId,
    Map<skir.ResourceOperationId, skir.OperationAvailability>
  >
  _operations;

  /// Where the Realm let each saved resource be dropped, by operation.
  final Map<
    skir.ResourceId,
    Map<skir.ResourceOperationId, Set<skir.ResourceId>>
  >
  drops;

  /// What the Realm said the types mean that each saved resource names.
  final Map<skir.ResourceId, List<skir.ResolvedContentType>> _types;

  /// What the Realm said it shares with each saved resource.
  final Map<skir.ResourceId, List<skir.InspectorSection>> _shared;

  /// What the Realm shares with [resource] of [document], before any change.
  List<skir.InspectorSection> sharedWith(
    skir.ResourceId resource,
    AuthoringDocument document,
  ) =>
      _shared[resource] ??
      _shared[_ofType[_typeOf(resource, document)]] ??
      const [];

  /// What the types mean that the saved content of [resources] decides.
  Map<skir.TypeDefinitionId, skir.ContentTypeMeaning> contentTypes(
    Iterable<skir.ResourceId> resources,
  ) => {
    for (final resource in resources)
      for (final type in _types[resource] ?? const <skir.ResolvedContentType>[])
        type.id: type.meaning,
  };

  /// As [contentTypes], with [to] wherever a meaning names [from], as after
  /// someone changed that type.
  Map<skir.TypeDefinitionId, skir.ContentTypeMeaning> contentTypesWith(
    Iterable<skir.ResourceId> resources,
    skir.TypeUse from,
    skir.TypeUse to,
  ) {
    final meaning = skir.ContentTypeMeaning.serializer;
    final use = skir.TypeUse.serializer;
    final template = skir.TypeTemplate.serializer;
    return contentTypes(resources).map(
      (id, said) => MapEntry(
        id,
        meaning.fromJsonCode(
          meaning
              .toJsonCode(said)
              .replaceAll(
                template.toJsonCode(from.portableTemplate),
                template.toJsonCode(to.portableTemplate),
              )
              .replaceAll(use.toJsonCode(from), use.toJsonCode(to)),
        ),
      ),
    );
  }

  late final Map<skir.TypeDefinitionId, skir.ResourceId> _ofType = {
    for (final id in _operations.keys) _typeOf(id, _asked)!: id,
  };

  /// One place of each kind a formula was completed at: the type of its
  /// resource and the fields that lead to it.
  late final Map<(skir.TypeDefinitionId?, String), skir.ValueLocation> _places =
      {for (final (at, _) in _completed.keys) _placeOf(at, _asked): at};

  static skir.TypeDefinitionId? _typeOf(
    skir.ResourceId resource,
    AuthoringDocument document,
  ) => document.resource(resource)?.configuration.definition;

  static (skir.TypeDefinitionId?, String) _placeOf(
    skir.ValueLocation at,
    AuthoringDocument document,
  ) => (
    _typeOf(at.resource, document),
    [
      for (final segment in at.path.segments)
        if (segment case skir.PathSegment_fieldWrapper(:final value))
          value.name,
    ].join("."),
  );

  /// Whether the Realm offers [operation] on [resource] of [document].
  skir.OperationAvailability availability(
    skir.ResourceOperationId operation,
    AuthoringDocument document,
    skir.ResourceId resource,
  ) {
    final answered =
        _operations[resource] ??
        _operations[_ofType[_typeOf(resource, document)]];
    return answered?[operation] ?? skir.OperationAvailability.hidden;
  }

  /// What can be written at the caret of [request], a formula in [document].
  skir.CompleteFormulaResponse completeFormula(
    skir.CompleteFormulaRequest request,
    AuthoringDocument document,
  ) {
    final word = FormulaWord.at(request.source, request.caret);
    if (word == null) {
      return skir.CompleteFormulaResponse.createCompletions(items: const []);
    }
    final place = _completed.containsKey((request.at, ""))
        ? request.at
        : _places[_placeOf(request.at, document)];
    final offered = place == null ? null : _completed[(place, word.receiver)];
    final typed = word.typed.toLowerCase();
    return skir.CompleteFormulaResponse.createCompletions(
      items: [
        for (final item in offered ?? const <skir.FormulaCompletion>[])
          if (item.label.toLowerCase().startsWith(typed))
            skir.FormulaCompletion(
              label: item.label,
              kind: item.kind,
              detail: item.detail,
              about: item.about,
              insert: item.insert,
              // The Realm was asked right after the receiver, with no word yet.
              replace: skir.FormulaTextSpan(
                start: word.start + item.replace.start - word.receiver.length,
                end: word.end,
              ),
            ),
      ],
    );
  }

  /// How the formula at [at] reads, null once [document] no longer holds the
  /// one the Realm was asked about.
  skir.DisplayFormulaResponse? displayFormula(
    skir.ValueLocation at,
    AuthoringDocument document,
  ) => document.read(at) == _asked.read(at) ? _displays[at] : null;

  /// What the text of [request] means, null for a text the Realm was not asked
  /// about.
  skir.ExplainFormulaResponse? explainFormula(
    skir.ExplainFormulaRequest request,
  ) => _explanations[(request.at, request.source)];
}

/// The word at a caret in a formula, and the value it is read from.
@immutable
final class FormulaWord {
  const FormulaWord._({
    required this.receiver,
    required this.typed,
    required this.start,
    required this.end,
  });

  /// The word at [caret] of [source], or null where a formula holds plain text
  /// or a comment.
  static FormulaWord? at(String source, int caret) {
    if (!_isCode(source, caret)) return null;
    var start = caret;
    while (start > 0 && _name.hasMatch(source[start - 1])) {
      start--;
    }
    var end = caret;
    while (end < source.length && _name.hasMatch(source[end])) {
      end++;
    }
    var receiver = start;
    while (receiver > 0 &&
        (source[receiver - 1] == "." || _name.hasMatch(source[receiver - 1]))) {
      receiver--;
    }
    // What a call or an index gives is read from no name.
    final unnamed =
        receiver < start &&
        (source[receiver] == "." ||
            receiver > 0 && ")]\"".contains(source[receiver - 1]));
    return FormulaWord._(
      receiver: unnamed ? "?" : source.substring(receiver, start),
      typed: source.substring(start, caret),
      start: start,
      end: end,
    );
  }

  static final _name = RegExp("[A-Za-z0-9_`]");

  /// Whether [caret] stands outside plain text and comments: within quotes only
  /// what `\${` opens is read.
  static bool _isCode(String source, int caret) {
    final braces = <int>[0];
    var quoted = false;
    for (var index = 0; index < caret; index++) {
      final next = source.startsWith(RegExp(r"\$\{|//"), index)
          ? source.substring(index, index + 2)
          : source[index];
      switch ((quoted, next)) {
        case (true, r"\"):
          index++;
        case (true, r"${"):
          braces.add(0);
          quoted = false;
          index++;
        case (true, '"'):
          quoted = false;
        case (false, '"'):
          quoted = true;
        case (false, "//"):
          final line = source.indexOf("\n", index);
          if (line == -1 || line >= caret) return false;
          index = line;
        case (false, "{"):
          braces.last++;
        case (false, "}") when braces.last > 0:
          braces.last--;
        case (false, "}") when braces.length > 1:
          braces.removeLast();
          quoted = true;
        default:
      }
    }
    return !quoted;
  }

  /// The names before the word with their dots, such as `event.player.`, empty
  /// for a word that starts a value.
  final String receiver;

  /// The part of the word before the caret.
  final String typed;

  /// Where the whole word starts and ends in the source.
  final int start;
  final int end;
}

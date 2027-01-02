import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";

/// One operation a Realm offers on its resources, as its declaration
/// presents it.
///
/// The [effect] is what a run of the operation does to the document; the
/// Realm double prepares it as the operation's preview and keeps the result
/// once the user confirms. A [disabledBecause] reason makes the Realm offer
/// the operation disabled.
final class RealmOperation {
  const RealmOperation(
    this.name, {
    required this.group,
    String? label,
    this.inspector = RealmOperationInspector.outlined,
    this.shortcut,
    this.consequence,
    this.consequenceOf,
    this.effect,
    this.disabledBecause,
  }) : label = label ?? name,
       _published = null,
       availability = null,
       destinations = null;

  /// The operation a Realm published as [definition], with what running it does
  /// to the document. The catalog that declares it already holds its capability.
  RealmOperation.published(
    skir.ResourceOperationDefinition definition, {
    required this.effect,
    required this.availability,
    this.consequenceOf,
    this.destinations,
  }) : _published = definition,
       name = definition.id.declaration,
       label = definition.presentation.label,
       group = definition.presentation.group,
       inspector = switch (definition.presentation.inspector) {
         skir.OperationInspector_buttonWrapper(
           value: skir.ButtonVariant.filled,
         ) =>
           RealmOperationInspector.filled,
         skir.OperationInspector_buttonWrapper() =>
           RealmOperationInspector.outlined,
         _ => RealmOperationInspector.hidden,
       },
       shortcut = definition.presentation.shortcut,
       consequence = null,
       disabledBecause = null;

  /// Duplicates the selected resources; an edit button in the inspector.
  const RealmOperation.duplicate({String? disabledBecause})
    : this(
        "Duplicate",
        group: skir.OperationGroup.edit,
        shortcut: skir.OperationShortcut.duplicate,
        disabledBecause: disabledBecause,
      );

  /// Moves the selected resources by dropping them on a new owner; it stays
  /// out of the inspector.
  const RealmOperation.moveTo({String? disabledBecause})
    : this(
        "MoveToOwner",
        label: "Move to",
        group: skir.OperationGroup.organize,
        inspector: RealmOperationInspector.hidden,
        disabledBecause: disabledBecause,
      );

  /// Deletes the selected resources once the user held it, which undo takes
  /// back; bound to the delete key and shown as a destructive filled button.
  const RealmOperation.delete({String? disabledBecause})
    : this(
        "Delete",
        group: skir.OperationGroup.destructive,
        inspector: RealmOperationInspector.filled,
        shortcut: skir.OperationShortcut.delete,
        consequence: const RealmConsequence.undoable(),
        effect: _delete,
        disabledBecause: disabledBecause,
      );

  final skir.ResourceOperationDefinition? _published;

  /// The declaration name; also names its capability.
  final String name;
  final String label;
  final skir.OperationGroup group;
  final RealmOperationInspector inspector;
  final skir.OperationShortcut? shortcut;
  final RealmConsequence? consequence;

  /// What it leads to on the selected resources, where that differs.
  final RealmConsequence? Function(
    AuthoringDocument document,
    List<skir.ResourceId> targets,
  )?
  consequenceOf;
  final void Function(RealmOperationRun run)? effect;
  final String? disabledBecause;

  /// Whether the operation is offered on the selected resources; null offers it
  /// on every resource.
  final skir.OperationAvailability Function(
    AuthoringDocument document,
    List<skir.ResourceId> targets,
  )?
  availability;

  /// The resources the operation's drop field takes for the selected ones; null
  /// takes none.
  final Set<skir.ResourceId> Function(
    AuthoringDocument document,
    List<skir.ResourceId> targets,
  )?
  destinations;

  static void _delete(RealmOperationRun run) =>
      run.targets.forEach(run.edit.delete);

  /// Whether the Realm offers this on [targets] of [document].
  skir.OperationAvailability _on(
    AuthoringDocument document,
    List<skir.ResourceId> targets,
  ) => switch (disabledBecause) {
    final reason? => skir.OperationAvailability.wrapDisabled(reason),
    null =>
      definition.targets.cardinality == skir.OperationCardinality.single &&
              targets.length != 1
          ? skir.OperationAvailability.hidden
          : availability?.call(document, targets) ??
                skir.OperationAvailability.enabled,
  };

  skir.Consequence? _leadsTo(
    AuthoringDocument document,
    List<skir.ResourceId> targets,
  ) => (consequenceOf?.call(document, targets) ?? consequence)?.told;

  /// The fields of this operation's input that hold nothing yet in [input].
  List<String> _missingFrom(AuthoringDocument document, skir.DataValue? input) {
    final type = document.catalog.snapshot.capabilities
        .whereType<skir.CapabilityDefinition_authoringWrapper>()
        .firstWhereOrNull((it) => it.value.capabilityId == capability)
        ?.value
        .input
        ?.type;
    final use = type == null ? null : document.catalog.namedUse(type);
    if (use == null) return const [];
    return [
      for (final field in document.catalog.fields(selectionOfUse(use)))
        if (field.type is! skir.TypeUse_nullableWrapper &&
            (input?.authoredField(field.template.key)?.authoredPayload ??
                    skir.DataValue.unfilled) ==
                skir.DataValue.unfilled)
          field.template.key,
    ];
  }

  /// The capability that prepares this operation.
  skir.CapabilityId get capability =>
      _published?.capability ?? skir.CapabilityId(value: "operations:$name");

  skir.ResourceOperationDefinition get definition =>
      _published ??
      skir.ResourceOperationDefinition(
        id: skir.ResourceOperationId(
          artifact: "typewriter",
          sourcePart: "main",
          declaration: "com.typewritermc.operations.$name",
        ),
        targets: skir.OperationTargets(
          subject: skir.ResourceMatch.anyResource,
          cardinality: skir.OperationCardinality.selection,
        ),
        capability: capability,
        drop: inspector == RealmOperationInspector.hidden
            ? skir.OperationDrop(
                input: editorRootPath.field("destination"),
                hint: "Move here",
              )
            : null,
        presentation: skir.OperationPresentation(
          label: label,
          description: "$name the resource",
          icon: "",
          group: group,
          order: 0,
          tone: group == skir.OperationGroup.destructive
              ? skir.HeaderActionTone.destructive
              : skir.HeaderActionTone.neutral,
          inspector: switch (inspector) {
            RealmOperationInspector.hidden => skir.OperationInspector.hidden,
            RealmOperationInspector.outlined =>
              skir.OperationInspector.wrapButton(skir.ButtonVariant.outlined),
            RealmOperationInspector.filled =>
              skir.OperationInspector.wrapButton(skir.ButtonVariant.filled),
          },
          shortcut: shortcut,
        ),
      );

  @override
  String toString() => name;
}

/// One run of an operation: what it is given and what it does.
final class RealmOperationRun {
  RealmOperationRun(this.edit, this.targets, this.input);

  /// The change the run prepares.
  final AuthoringEdit edit;

  /// The selected resources.
  final List<skir.ResourceId> targets;

  /// What the user filled in; null for an operation that asks nothing.
  final skir.DataValue? input;

  /// The resources selected after the run; null keeps the selection.
  List<skir.ResourceId>? selection;

  /// The resource the user chose for the input [field].
  skir.ResourceId chosen(String field) =>
      skir.ResourceId(value: input!.authoredField(field)!.authoredString!);

  /// The point on a graph the user chose for the input [field], if any.
  Offset? anchor(String field) {
    final point = input?.authoredField(field);
    return switch ((
      point?.authoredField("x")?.authoredPayload,
      point?.authoredField("y")?.authoredPayload,
    )) {
      (
        skir.DataValue_floatWrapper(value: final x),
        skir.DataValue_floatWrapper(value: final y),
      ) =>
        Offset(x, y),
      _ => null,
    };
  }
}

/// How the inspector shows an operation.
enum RealmOperationInspector { hidden, outlined, filled }

/// What an operation leads to, as its declaration tells it.
final class RealmConsequence {
  const RealmConsequence.undoable({this.outcome, this.readFirst})
    : _weight = HoldWeight.light;
  const RealmConsequence.repairable({this.outcome, this.readFirst})
    : _weight = HoldWeight.heavy;
  const RealmConsequence.forGood({this.outcome, this.readFirst})
    : _weight = HoldWeight.permanent;

  final HoldWeight _weight;
  final String? outcome;
  final String? readFirst;

  skir.Consequence get told => skir.Consequence(
    outcome: outcome == null ? null : textLiteral(outcome!),
    recovery: switch (_weight) {
      HoldWeight.light => skir.Recovery.undo,
      HoldWeight.heavy => skir.Recovery.byHand,
      HoldWeight.permanent => skir.Recovery.never,
    },
    readFirst: readFirst == null ? null : textLiteral(readFirst!),
  );
}

/// The authoring side of one Realm: its saved document, the saves it
/// received, the operations it offers and the publication it reports.
///
/// Replaces the Realm's authoring capabilities, the boundary the panel's
/// workspace reads saved content from and sends edits to. A confirmed save is
/// kept: the next observation shows it, as it would after a real save. It
/// checks no expectations and enforces no rules; component tests and
/// journeys prove those on a real Realm.
///
/// Saves are confirmed as they arrive unless [holdSaves] is set; then each
/// waits in [saves] until the test answers it, the way a slow or lost reply
/// reaches the panel.
final class FakeRealm {
  FakeRealm({
    required this.scope,
    required this.name,
    required AuthoringDocument document,
    List<RealmOperation> operations = const [],
    this.starts = const {},
    this.answers,
    skir.PublicationView? review,
  }) : _operations = operations,
       _observation = AsyncData(
         _withWindow(_withCapabilities(document, operations)),
       ) {
    // The Realm names every state it saves, and the panel refuses to read from
    // one without a name.
    if (this.document.confirmedObservation == null) {
      _observation = AsyncData(_withObservation(this.document));
    }
    publication = TestPublicationRepository(
      scope,
      initial: PublicationObservation.available(
        review ??
            skir.PublicationView(
              id: skir.PublicationViewId(value: "test:empty"),
              status: skir.PublicationStatus.createEmpty(notices: const []),
            ),
      ),
    );
  }

  final AuthoringScope scope;
  final String name;
  final List<RealmOperation> _operations;

  /// The operations as the Realm lists them, by group and place in it.
  late final List<RealmOperation> _inOrder = _operations.sortedByCompare(
    (operation) => operation.definition,
    (left, right) {
      final (one, other) = (left.presentation, right.presentation);
      final group =
          operationGroupRank(one.group) - operationGroupRank(other.group);
      if (group != 0) return group;
      final order = one.order.compareTo(other.order);
      if (order != 0) return order;
      return left.capability.value.compareTo(right.capability.value);
    },
  );

  /// How the Realm starts a record of a type. One without a start begins with
  /// the catalog default of every field.
  final RealmStarts starts;

  /// What the Realm of the content answers about its formulas; null leaves them
  /// as they are stored, since only a Realm understands them.
  final RealmAnswers? answers;
  AsyncValue<AuthoringDocument> _observation;
  final _listeners = <void Function()>[];
  final _saves = <RealmSave>[];
  var _closed = false;

  /// How long the Realm takes to answer a request.
  Duration latency = Duration.zero;

  /// Whether it stands in for every other Realm too, for a person who switches
  /// between them. Otherwise asking for another one is a mistake.
  bool servesEveryRealm = false;

  /// Whether saves wait in [saves] for the test to answer them; otherwise
  /// the Realm confirms each one after [latency].
  bool holdSaves = false;

  /// What someone else saves just before the next save of the panel arrives,
  /// which the Realm then refuses as a conflict.
  void Function(AuthoringEdit edit)? savedFirst;

  /// The error the next refresh of the saved document fails with; null
  /// lets refreshes read the saved document.
  Object? refreshFailure;

  /// Replaces how the Realm prepares a value for a new resource or field;
  /// by default it fills every field with its catalog default.
  Future<skir.PreparedValue> Function(skir.ValuePreparationRequest request)?
  answerPrepareValue;

  /// Replaces how the Realm answers one step of an interactive preparation;
  /// by default it asks for every unfilled field.
  Future<skir.PrepareValueResult> Function(skir.PreparationOperation step)?
  answerPrepareStep;

  /// Replaces where the Realm lets dragged resources land; by default
  /// where the seeded operations take them.
  Future<skir.ResolveDropCandidatesResult> Function(
    skir.ResolveDropCandidatesRequest request,
  )?
  answerDropCandidates;

  /// Replaces which operations the Realm offers on resources; by default
  /// the operations the world seeded.
  Future<skir.ResolveResourceOperationsResult> Function(
    skir.ResolveResourceOperationsRequest request,
  )?
  answerResourceOperations;

  /// Replaces how the Realm prepares an operation the user runs; by default
  /// it previews the seeded operation's effect.
  Future<skir.AuthoringActionResult> Function(
    skir.PrepareAuthoringActionRequest request,
  )?
  answerPrepareAction;

  /// Replaces what the Realm answers to a live presentation search, such as
  /// the candidates of an operation field; by default it has no search.
  Stream<skir.RealmPresentationSearchUpdate> Function(
    skir.RealmPresentationSearchRequest request,
  )?
  answerWatchSearch;

  /// Replaces how the Realm answers a refresh of the saved document, such as
  /// a refresh the test answers later; by default it reads [document].
  Future<AuthoringDocument> Function()? answerRefresh;

  /// Replaces how the Realm answers a collection read; by default it answers
  /// with [readCollection].
  Future<skir.ReadCollectionResponse> Function(
    skir.ReadCollectionRequest request,
  )?
  answerReadCollection;

  /// Replaces what a formula can read at its caret; by default what [answers]
  /// hold.
  Future<skir.CompleteFormulaResponse> Function(
    skir.CompleteFormulaRequest request,
  )?
  answerCompleteFormula;

  /// The types that creators made, as an ask for them is answered. None by
  /// default.
  Future<skir.OfferTypesResponse> Function(skir.OfferTypesRequest request)?
  answerOfferTypes;

  /// Replaces what the types mean that the content of resources decides; by
  /// default what [answers] hold for the saved content.
  Future<skir.ResolveContentTypesResponse> Function(
    skir.ResolveContentTypesRequest request,
  )?
  answerContentTypes;

  final _contentTypeAsks = <skir.ResolveContentTypesRequest>[];

  /// Every ask for what such types mean, in order.
  List<skir.ResolveContentTypesRequest> get contentTypeAsks =>
      List.unmodifiable(_contentTypeAsks);

  final _formulaCompletions = <skir.CompleteFormulaRequest>[];

  /// Every formula completion the Realm was asked for, in order.
  List<skir.CompleteFormulaRequest> get formulaCompletions =>
      List.unmodifiable(_formulaCompletions);

  /// Answers what a computation gives for a payload. Only the extension that
  /// declares one knows, so by default asking fails.
  Future<skir.ComputationResult> Function(
    skir.CapabilityId capability,
    skir.DataValue payload,
  )?
  answerComputation;

  /// Replaces how a saved formula reads now; by default as [answers] hold it,
  /// else as it is stored.
  Future<skir.DisplayFormulaResponse> Function(
    skir.DisplayFormulaRequest request,
  )?
  answerDisplayFormula;

  final _formulaDisplays = <skir.DisplayFormulaRequest>[];

  /// Every formula the Realm was asked to display, in order.
  List<skir.DisplayFormulaRequest> get formulaDisplays =>
      List.unmodifiable(_formulaDisplays);

  skir.DisplayFormulaResponse _storedDisplay(skir.ValueLocation at) =>
      skir.DisplayFormulaResponse.createDisplay(
        text: switch (document.read(at)) {
          PortablePathValue(:final value) =>
            value.authoredField("source")?.authoredString ?? "",
          _ => "",
        },
        names: const [],
      );

  /// Replaces what the text of a formula means; by default what [answers] hold,
  /// else that it is right and nothing more.
  Future<skir.ExplainFormulaResponse> Function(
    skir.ExplainFormulaRequest request,
  )?
  answerExplainFormula;

  /// Answers which inputs would fix a formula; by default none.
  Future<skir.PrepareInputFixesResponse> Function(
    skir.PrepareInputFixesRequest request,
  )?
  answerPrepareInputFixes;

  final _collectionReads = <skir.ReadCollectionRequest>[];

  /// Every collection read the Realm received, in the order it received them.
  List<skir.ReadCollectionRequest> get collectionReads =>
      List.unmodifiable(_collectionReads);

  /// The publication the Realm reports for its content.
  late final TestPublicationRepository publication;

  /// The saved document, including every save the Realm confirmed.
  AuthoringDocument get document => _observation.requireValue;

  /// Every save the Realm received, in the order it received them.
  List<RealmSave> get saves => List.unmodifiable(_saves);

  /// Whether the Realm is away, as when its own link is cut while the panel
  /// stays connected: nothing receives a save until it [returns].
  bool away = false;

  /// Why the panel cannot prepare a save, such as missing credentials; null
  /// lets saves be sent. Nothing reaches the Realm while it is set.
  String? unpreparable;

  /// How many saves the panel sent while the Realm was [away]; none of them
  /// reached it.
  int missedSaves = 0;

  /// Takes the Realm away; see [away].
  void goAway() => away = true;

  /// Brings the Realm back; later saves reach it.
  void returns() => away = false;

  /// Applies an edit someone else saved, the way a second author's save
  /// reaches this panel.
  void remoteChange(void Function(AuthoringEdit edit) change) {
    final edit = AuthoringEdit.fromDocument(document);
    change(edit);
    final before = document;
    serve(_observed(edit));
    _remember(before, document, author: _someoneElse);
  }

  /// Saves the [value] a server gave for the field at [at] as a commit of this
  /// user, the way the panel engine does, and returns the commit.
  skir.AuthoringCommitId fill(skir.ValueLocation at, skir.DataValue value) {
    final before = document;
    serve(_observed(AuthoringEdit.fromDocument(before)..set(at, value)));
    _remember(before, document);
    return _history.last.commit.id;
  }

  var _observations = 0;

  /// [edit] as the Realm saves it: a document with a new observation.
  AuthoringDocument _observed(AuthoringEdit edit) =>
      _withObservation(edit.toDocument());

  /// [document] as the Realm saves it, with a new observation.
  AuthoringDocument _withObservation(AuthoringDocument document) =>
      document.copyWith(
        window: fixtureWindow,
        confirmedObservation: skir.AuthoringObservationId(
          value: "${scope.realmId.id}:saved:${++_observations}",
        ),
      );

  /// Replaces the saved document, such as one typed by a newer catalog.
  void serve(AuthoringDocument document) =>
      _publish(AsyncData(_withWindow(document)));

  /// Makes the saved document unreadable with [error], as when the Realm
  /// cannot be reached.
  void fail(Object error) =>
      _publish(AsyncError<AuthoringDocument>(error, StackTrace.current));

  void _publish(AsyncValue<AuthoringDocument> next) {
    _observation = next;
    for (final listener in [..._listeners]) {
      listener();
    }
  }

  /// Where each operation offered on [targets] takes them.
  Iterable<(RealmOperation, Set<skir.ResourceId>)> _dropsOf(
    List<skir.ResourceId> targets,
  ) sync* {
    for (final operation in _operations) {
      final destinations = operation.destinations;
      if (destinations == null ||
          operation.definition.drop == null ||
          operation._on(document, targets) !=
              skir.OperationAvailability.enabled) {
        continue;
      }
      yield (operation, destinations(document, targets));
    }
  }

  /// What the operation field [source] names offers; everything for one of an
  /// operation without [RealmOperation.destinations].
  Set<skir.ResourceId> _operationCandidates(
    skir.OperationCandidateCollection source,
    Iterable<skir.ResourceId> all,
  ) =>
      _operations
          .firstWhereOrNull(
            (operation) => source.capability.value.startsWith(
              "${operation.capability.value}/candidates/",
            ),
          )
          ?.destinations
          ?.call(document, source.invocation.targets.toList()) ??
      all.toSet();

  /// Reads the resources whose name holds the search text, ordered by name and
  /// ID, from the saved document with the caller's unsaved edits over it, and
  /// only those asked for by name, type or saved owner when any are. For a link it
  /// reads what the panel itself plans as targets. It applies no other restriction and ranks
  /// nothing; the Realm's own tests prove those.
  skir.ReadCollectionResponse readCollection(
    skir.ReadCollectionRequest request,
  ) {
    final saved = document;
    if (request.context.confirmedObservation != saved.confirmedObservation) {
      return skir.ReadCollectionResponse.createStaleObservationError(
        actual: saved.confirmedObservation!,
      );
    }
    final working = {
      for (final entry in saved.entries.values) entry.id: entry.content,
      for (final upsert in request.context.overlay.upserts)
        upsert.resource: upsert.content,
    };
    request.context.overlay.removals.forEach(working.remove);
    final text = request.search.toLowerCase();
    if (request.source case skir.CollectionReadSource_reportedWrapper(
      :final value,
    )) {
      return saved.catalog.reportedValues(value, text, request.range);
    }
    // The links are the saved ones, also those of an unsaved edit.
    final kept = switch (request.filter) {
      null => working.keys.toSet(),
      final filter =>
        saved
            .copyWith(
              entries: {
                for (final MapEntry(key: id, value: record) in working.entries)
                  id: skir.AuthoringResource(id: id, content: record),
              },
            )
            .resourcesMatching(filter),
    };
    final offered = switch (request.source) {
      skir.CollectionReadSource_linkTargetsWrapper(:final value) =>
        _linkTargets(value, saved.catalog, working),
      skir.CollectionReadSource_operationCandidatesWrapper(:final value) =>
        _operationCandidates(value, working.keys),
      _ => working.keys.toSet(),
    };
    if (offered == null) {
      return skir.ReadCollectionResponse.createInvalidError(
        diagnostics: [
          skir.AuthoringDiagnostic(
            code: "collection.invalid",
            message: "The resource has no link at the asked place.",
            resource: null,
            path: null,
          ),
        ],
      );
    }
    final found =
        [
          for (final MapEntry(key: id, value: record) in working.entries)
            if (saved.catalog.appearanceOf(record).label.toLowerCase()
                case final name
                when offered.contains(id) &&
                    kept.contains(id) &&
                    (request.among?.contains(id) ?? true) &&
                    name.contains(text))
              (name, id),
        ].sorted(
          (left, right) => switch (left.$1.compareTo(right.$1)) {
            0 => left.$2.value.compareTo(right.$2.value),
            final order => order,
          },
        );
    return skir.ReadCollectionResponse.createRows(
      rows: [
        for (final (_, id)
            in found.skip(request.range.from).take(request.range.limit))
          skir.CollectionReadRow(key: skir.resourceIdValue(id), resource: null),
      ],
      total: found.length,
    );
  }

  /// The saved document with the unsaved edits of [context] over it. Its links
  /// are the saved ones.
  AuthoringDocument _workingOn(skir.OperationWorkingContext context) =>
      document.copyWith(
        entries: {
          for (final MapEntry(:key, :value) in document.entries.entries)
            if (!context.overlay.removals.contains(key)) key: value,
          for (final upsert in context.overlay.upserts)
            upsert.resource: skir.AuthoringResource(
              id: upsert.resource,
              content: upsert.content,
            ),
        },
      );

  /// Null where the Realm refuses the read, since there is no link to make.
  Set<skir.ResourceId>? _linkTargets(
    skir.LinkTargetCollection source,
    CheckedEditorCatalog catalog,
    Map<skir.ResourceId, skir.AuthoringRecord> working,
  ) {
    final plans = AuthoringDocument(
      catalog: catalog,
      entries: {
        for (final MapEntry(key: id, value: record) in working.entries)
          id: skir.AuthoringResource(id: id, content: record),
      },
      links: const [],
    ).linkPlans(catalog: catalog, source: source.link);
    return switch (plans) {
      PortableLinkPlanUnavailable() => null,
      PortableLinkPlanReady(:final plans) => {
        for (final plan in plans)
          for (final target in plan.targets) target.resource,
      },
    };
  }

  /// The edit each committed submission carried, by key.
  final _committed = <String, skir.PreparedEdit>{};

  /// The reply to a committed submission: the current saved state.
  skir.CommitPreparedEditResponse get _committedReply =>
      skir.CommitPreparedEditResponse.createCommitted(
        commit: _history.last.commit.id,
        state: document.savedState,
      );

  static final _author = skir.PrincipalId(kind: "user", id: "author");
  static final _someoneElse = skir.PrincipalId(kind: "user", id: "other");

  /// What the Realm remembers of its commits, oldest first.
  final _history =
      <
        ({
          AuthoringDocument before,
          AuthoringDocument after,
          skir.AuthoringCommit commit,
        })
      >[];

  /// The commits an undo or redo reversed, in order.
  List<skir.AuthoringCommitId> get undone => [
    for (final remembered in _history) ?remembered.commit.undoes,
  ];

  void _remember(
    AuthoringDocument before,
    AuthoringDocument after, {
    skir.PrincipalId? author,
    skir.AuthoringCommitId? undoes,
  }) {
    final position = _history.length + 1;
    _history.add((
      before: before,
      after: after,
      commit: skir.AuthoringCommit(
        id: skir.AuthoringCommitId(value: "commit:$position"),
        position: position,
        actor: skir.AuthoringActor(
          principal: author ?? _author,
          initiatedBy: null,
          participants: const [],
          filled: null,
        ),
        committedAt: DateTime.utc(2026),
        changes: [
          for (final id in {...before.entries.keys, ...after.entries.keys})
            if (before.resource(id) != after.resource(id))
              skir.SavedChange(
                at: skir.ValueLocation(
                  resource: id,
                  path: skir.ValuePath(segments: const []),
                ),
                change: skir.SavedChangeKind.createResource(
                  before: before.resource(id),
                  after: after.resource(id),
                ),
              ),
        ],
        undoes: undoes,
      ),
    ));
  }

  skir.QueryAuthoringHistoryResponse _readHistory(
    skir.QueryAuthoringHistoryRequest request,
  ) => skir.QueryAuthoringHistoryResponse.wrapCommits(
    _history.reversed
        .map((remembered) => remembered.commit)
        .where(
          (commit) => switch (request.before) {
            null => true,
            final before => commit.position < before,
          },
        )
        .take(request.limit)
        .toList(),
  );

  /// Puts back each resource the commit changed with the links it held, and
  /// refuses when one changed since. The Realm's own tests prove its finer
  /// rules.
  skir.UndoAuthoringCommitResponse _undo(
    skir.UndoAuthoringCommitRequest request,
  ) {
    final (:before, :after, :commit) = _history.firstWhere(
      (remembered) => remembered.commit.id == request.commit,
    );
    final saved = document;
    final changed = {for (final change in commit.changes) change.at.resource};
    final conflicts = [
      for (final id in changed)
        if (saved.resource(id) != after.resource(id))
          skir.UndoConflict(
            at: skir.ValueLocation(
              resource: id,
              path: skir.ValuePath(segments: const []),
            ),
            obstacle: skir.UndoObstacle.wrapChangedBy(_history.last.commit.id),
          ),
    ];
    if (conflicts.isNotEmpty) {
      return skir.UndoAuthoringCommitResponse.wrapUndoConflictError(conflicts);
    }
    bool touches(skir.LinkProjection link) =>
        changed.contains(link.first) || changed.contains(link.second);
    serve(
      _withObservation(
        saved.copyWith(
          entries: {
            for (final entry in saved.entries.values)
              if (!changed.contains(entry.id)) entry.id: entry,
            for (final id in changed) id: ?before.entry(id),
          },
          links: [
            ...saved.links.whereNot(touches),
            ...before.links.where(touches),
          ],
        ),
      ),
    );
    _remember(saved, document, undoes: commit.id);
    return skir.UndoAuthoringCommitResponse.createCommitted(
      commit: _history.last.commit.id,
      state: document.savedState,
    );
  }

  /// The history boundary, for components composed without the panel; the
  /// panel reaches it through [overrides].
  late final RealmHistory history = RealmHistory(
    author: () => _author,
    read: (request) => _answer(() => _readHistory(request)),
    undo: (request, {required resources}) => PreparedCommit(
      id: request.submission.key,
      label: "Undo in $name",
      resources: {
        for (final resource in resources)
          (scope.organizationId, scope.realmId, resource),
      },
      replay: SubmissionReplay.identicalRequest,
      send: () async {
        if (away) return _unanswered;
        final response = await _answer(() => _undo(request));
        return response is skir.UndoAuthoringCommitResponse_committedWrapper
            ? SubmissionResult.confirmed(response)
            : SubmissionResult.rejected(
                message: response.rejectionMessage,
                response: response,
              );
      },
    ),
  );

  /// What a request comes to while the Realm is [away].
  static const _unanswered = SubmissionResult<Never>.undelivered(
    message: "Nothing answered; the service may be away",
  );

  Future<skir.CommitPreparedEditResponse> _receive(
    skir.CommitPreparedEditRequest commit,
  ) {
    final save = RealmSave._(this, commit.edit, commit.submission.key);
    _saves.add(save);
    if (_committed[commit.submission.key] case final first?) {
      // A repeat applies nothing and answers with the current saved state.
      unawaited(
        _reply(
          () => save._response.complete(
            first == commit.edit
                ? _committedReply
                : _submissionReused(commit.submission.key),
          ),
        ),
      );
    } else if (savedFirst case final change?) {
      savedFirst = null;
      remoteChange(change);
      unawaited(
        _reply(
          () => save.reject(
            skir.CommitPreparedEditResponse.wrapConflictError(const []),
          ),
        ),
      );
    } else if (!holdSaves) {
      unawaited(_reply(save.confirm));
    }
    return save._response.future;
  }

  Future<void> _reply(void Function() answer) async {
    await Future<void>.delayed(latency);
    if (!_closed) answer();
  }

  Future<T> _answer<T>(T Function() answer) async {
    await Future<void>.delayed(latency);
    return answer();
  }

  /// The save boundary, for components composed without the panel, such as
  /// stories; the panel reaches it through [overrides].
  late final RealmEditPersistence persistence = RealmEditPersistence(
    // Resources are named as the panel's Realm persistence names them, so
    // the Realm's changes attribute these saves to the Realm.
    reservations: (edits) => {
      for (final edit in edits)
        for (final resource in edit.editedResources)
          (scope.organizationId, scope.realmId, resource),
    },
    observe: () async {
      if (refreshFailure case final error?) throw error;
      return answerRefresh?.call() ?? document;
    },
    request: (commit) => PreparedCommit(
      id: commit.submission.key,
      label: "Save to $name",
      resources: {
        for (final resource in commit.edit.editedResources)
          (scope.organizationId, scope.realmId, resource),
      },
      replay: SubmissionReplay.identicalRequest,
      send: () async {
        if (unpreparable case final message?) {
          return SubmissionResult.notSubmitted(message: message);
        }
        if (away) {
          missedSaves++;
          return _unanswered;
        }
        final response = await _receive(commit);
        return switch (response) {
          skir.CommitPreparedEditResponse_internalErrorWrapper() ||
          skir.CommitPreparedEditResponse_unknown() =>
            SubmissionResult.uncertain(
              message: "The Realm's answer is unknown",
              cause: response,
              stackTrace: StackTrace.current,
            ),
          skir.CommitPreparedEditResponse_committedWrapper() =>
            SubmissionResult.confirmed(response),
          _ => SubmissionResult.rejected(
            message: response.rejectionMessage,
            response: response,
          ),
        };
      },
    ),
  );

  Future<skir.InspectResourceResult> Function(
    skir.InspectResourceRequest request,
  )?
  answerInspection;

  /// The authoring commands, for components composed without the panel.
  late final AuthoredResourceCommands commands = AuthoredResourceCommands(
    previewTypeArguments: ({required resource, required requested}) async =>
        throw StateError("The Realm double changes no type arguments"),
    prepareTypeArguments: (_) async =>
        throw StateError("The Realm double changes no type arguments"),
    prepareValue: (request) =>
        answerPrepareValue?.call(request) ??
        _answer(() => document.prepareValue(request, starts: starts)),
    prepareStep: (step) =>
        answerPrepareStep?.call(step) ??
        _answer(() => document.prepareStep(step, starts: starts)),
    invokeCommand: ({required capabilityId, required payload}) async =>
        throw StateError("The Realm double runs no commands"),
    compute:
        ({
          required capabilityId,
          required payload,
          required expectedResultType,
        }) async =>
            await answerComputation?.call(capabilityId, payload) ??
            (throw StateError("The Realm double computes nothing")),
    readCollection: (request) {
      _collectionReads.add(request);
      return answerReadCollection?.call(request) ??
          _answer(() => readCollection(request));
    },
    formulas: AuthoredFormulas(
      complete: (request) {
        _formulaCompletions.add(request);
        return answerCompleteFormula?.call(request) ??
            _answer(
              () =>
                  answers?.completeFormula(request, document) ??
                  skir.CompleteFormulaResponse.createCompletions(
                    items: const [],
                  ),
            );
      },
      display: (request) {
        _formulaDisplays.add(request);
        return answerDisplayFormula?.call(request) ??
            _answer(
              () =>
                  answers?.displayFormula(request.at, document) ??
                  _storedDisplay(request.at),
            );
      },
      explain: (request) =>
          answerExplainFormula?.call(request) ??
          _answer(
            () =>
                answers?.explainFormula(request) ??
                skir.ExplainFormulaResponse.wrapExplanation(
                  skir.FormulaExplanation.defaultInstance,
                ),
          ),
      prepareFixes: (request) =>
          answerPrepareInputFixes?.call(request) ??
          _answer(
            () => skir.PrepareInputFixesResponse.createFixes(items: const []),
          ),
    ),
    types: AuthoredTypes(
      offer: (request) =>
          answerOfferTypes?.call(request) ??
          _answer(() => skir.OfferTypesResponse.createOffered(types: const [])),
      resolve: (request) {
        _contentTypeAsks.add(request);
        return answerContentTypes?.call(request) ??
            _answer(
              () => contentTypesAre(
                answers?.contentTypes(request.resources) ?? const {},
              ),
            );
      },
    ),
    watchSearch: (request) =>
        answerWatchSearch?.call(request) ??
        Stream.error(StateError("The Realm double has no search")),
    reload: () async {},
    inspectResource: (request) =>
        answerInspection?.call(request) ??
        _answer(() {
          final working = _workingOn(request.context);
          return skir.InspectResourceResult.createResolved(
            revision: request.revision,
            sections: working.currentConfigurations(
              request.subject,
              answers?.sharedWith(request.subject, working) ?? const [],
            ),
          );
        }),
    resolveResourceOperations: (request) =>
        answerResourceOperations?.call(request) ??
        _answer(
          () => skir.ResolveResourceOperationsResult.wrapResolved(
            skir.ResolvedResourceOperations(
              operations: [
                for (final operation in _inOrder)
                  if (operation._on(
                        document,
                        request.invocation.targets.toList(),
                      )
                      case final availability
                      when availability != skir.OperationAvailability.hidden)
                    skir.ResolvedResourceOperation(
                      definition: operation.definition,
                      availability: availability,
                      consequence: operation._leadsTo(
                        document,
                        request.invocation.targets.toList(),
                      ),
                    ),
              ],
            ),
          ),
        ),
    resolveDropCandidates: (request) =>
        answerDropCandidates?.call(request) ??
        _answer(
          () => skir.ResolveDropCandidatesResult.wrapResolved([
            for (final (operation, destinations) in _dropsOf(
              request.invocation.targets.toList(),
            ))
              skir.DropCandidates(
                operation: operation.definition.id,
                destinations: destinations,
                complete: true,
              ),
          ]),
        ),
    prepareAuthoringAction: (request) =>
        answerPrepareAction?.call(request) ??
        _answer(() {
          if (request.action case skir.AuthoringAction_configurationWrapper(
            value: final change,
          )) {
            final edit = AuthoringEdit.fromDocument(_workingOn(request.context))
              ..changeConfiguration(request.invocation.targets.single, change);
            return skir.AuthoringActionResult.createPreview(
              invocationId: request.invocation.invocationId,
              inputRevision: request.inputRevision,
              edit: edit.prepare(),
              consequence: null,
              selection: skir.OperationSelectionEffect.unchanged,
            );
          }
          final action =
              (request.action as skir.AuthoringAction_operationWrapper).value;
          final operation = _operations.firstWhere(
            (operation) => operation.capability == action.capability,
            orElse: () => throw StateError(
              "The Realm offers no operation for ${action.capability.value}",
            ),
          );
          final missing = operation._missingFrom(document, action.input);
          if (missing.isNotEmpty) {
            return skir.AuthoringActionResult.createNeedsInput(
              invocationId: request.invocation.invocationId,
              inputRevision: request.inputRevision,
              normalizedInput: action.input,
              problems: [
                for (final field in missing)
                  skir.OperationInputProblem(
                    path: editorRootPath.field(field),
                    code: "required",
                    message: "Complete this input",
                  ),
              ],
              choices: const [],
            );
          }
          final run = RealmOperationRun(
            AuthoringEdit.fromDocument(document),
            request.invocation.targets.toList(),
            action.input,
          );
          operation.effect?.call(run);
          return skir.AuthoringActionResult.createPreview(
            invocationId: request.invocation.invocationId,
            inputRevision: request.inputRevision,
            edit: run.edit.prepare(),
            consequence: operation._leadsTo(document, run.targets),
            selection: switch (run.selection) {
              final selected? => skir.OperationSelectionEffect.wrapReplace(
                selected,
              ),
              null => skir.OperationSelectionEffect.unchanged,
            },
          );
        }),
  );

  /// Replaces the Realm's authoring capabilities for [scope].
  List<Override> get overrides => [
    realmPublicationRepositoryProvider.overrideWith(
      (ref, ids) => _serve(
        ids.$1,
        ids.$2,
        ConnectedPublicationRepository(
          publication,
          () => ref.watch(natsProvider.future),
        ),
      ),
    ),
    confirmedAuthoringDocumentProvider.overrideWith((ref, requested) {
      _serve(requested.organizationId, requested.realmId, null);
      _listeners.add(ref.invalidateSelf);
      ref.onDispose(() => _listeners.remove(ref.invalidateSelf));
      return _observation;
    }),
    realmEditPersistenceProvider.overrideWith(
      (ref, requested) =>
          _serve(requested.organizationId, requested.realmId, persistence),
    ),
    realmHistoryProvider.overrideWith(
      (ref, requested) =>
          _serve(requested.organizationId, requested.realmId, history),
    ),
    authoredResourceCommandsProvider.overrideWith(
      (ref, requested) =>
          _serve(requested.organizationId, requested.realmId, commands),
    ),
  ];

  T _serve<T>(skir.RecordId organization, skir.RecordId realm, T value) {
    if (!servesEveryRealm &&
        (organization != scope.organizationId || realm != scope.realmId)) {
      throw StateError(
        "The test world seeds the realm $name at $scope, "
        "not ${AuthoringScope(organizationId: organization, realmId: realm)}",
      );
    }
    return value;
  }

  /// Ends the Realm's observations.
  Future<void> close() async {
    _closed = true;
    _listeners.clear();
    await publication.close();
  }
}

/// One save the Realm received, answered by the Realm or, while it holds
/// saves, by the test.
final class RealmSave {
  RealmSave._(this._realm, this.edit, this.submission);

  final FakeRealm _realm;

  /// The edit the panel asked the Realm to save.
  final skir.PreparedEdit edit;

  /// The key the panel named this save attempt with.
  final String submission;

  final _response = Completer<skir.CommitPreparedEditResponse>();

  /// Whether the save was answered or its reply lost.
  bool get answered => _response.isCompleted;

  /// Keeps the edit and answers with the saved document, which shows it.
  /// [saved] replaces the document the Realm keeps, for a save another
  /// author's change reached first. Without [observed], the Realm's
  /// observation lags behind its reply: the reply settles the save, and other
  /// readers see the document once they refresh.
  void confirm({AuthoringDocument? saved, bool observed = true}) {
    final document = switch (saved) {
      null => _realm._observed(
        AuthoringEdit.fromDocument(_realm.document)..applyPrepared(edit),
      ),
      // Every saved state carries its observation, as the Realm's reply does.
      AuthoringDocument(confirmedObservation: null) => _realm._withObservation(
        saved,
      ),
      _ => saved,
    };
    _realm._remember(_realm.document, document);
    if (observed) {
      _realm.serve(document);
    } else {
      _realm._observation = AsyncData(document);
    }
    _realm._committed[submission] = edit;
    _response.complete(_realm._committedReply);
  }

  /// Refuses the save with [response] and keeps the saved document.
  void reject(skir.CommitPreparedEditResponse response) {
    if (response is skir.CommitPreparedEditResponse_committedWrapper) {
      throw ArgumentError("A refusal cannot answer committed; use confirm()");
    }
    _response.complete(response);
  }

  /// Loses the reply with [error], so the panel never learns whether the
  /// Realm kept the edit.
  void loseReply([Object? error]) => _response.completeError(
    error ?? StateError("The Realm's reply was lost"),
  );

  /// Keeps the edit but loses the reply with [error], as when the Realm saved
  /// it and restarted before answering. A resend under the same key is
  /// answered with the current saved state.
  void keepAndLoseReply([Object? error]) {
    _keep();
    _realm._committed[submission] = edit;
    loseReply(error);
  }

  /// Like [keepAndLoseReply], but the Realm no longer knows the key, so a
  /// resend waits for its answer like any other save.
  void keepLoseReplyAndForget([Object? error]) {
    _keep();
    loseReply(error);
  }

  void _keep() {
    final document = _realm._observed(
      AuthoringEdit.fromDocument(_realm.document)..applyPrepared(edit),
    );
    _realm
      .._remember(_realm.document, document)
      .._observation = AsyncData(document);
  }
}

/// The Realm's refusal of [submission] reused for a different edit.
skir.CommitPreparedEditResponse _submissionReused(String submission) =>
    skir.CommitPreparedEditResponse.wrapInvalidError(
      skir.AuthoringInvalid(
        diagnostics: [
          skir.AuthoringDiagnostic(
            code: "submission_reused",
            message:
                "Submission $submission was committed with a different edit.",
            resource: null,
            path: null,
          ),
        ],
      ),
    );

/// [document] with the window every saved state of a Realm carries.
AuthoringDocument _withWindow(AuthoringDocument document) =>
    document.copyWith(window: document.window ?? fixtureWindow);

/// [document] whose catalog declares a capability for each of [operations],
/// so the panel can prepare them.
AuthoringDocument _withCapabilities(
  AuthoringDocument document,
  List<RealmOperation> operations,
) {
  if (operations.isEmpty) return document;
  final snapshot = document.catalog.snapshot.toMutable()
    ..capabilities = [
      ...document.catalog.snapshot.capabilities,
      for (final operation in operations)
        if (operation._published == null)
          skir.CapabilityDefinition.createAuthoring(
            capabilityId: operation.capability,
            targets: operation.definition.targets,
            input: null,
          ),
    ];
  return document.copyWith(catalog: CheckedEditorCatalog(snapshot.toFrozen()));
}

/// How a Realm starts a record of each type, by the type and its arguments.
typedef RealmStarts = Map<skir.TypeSelection, RealmStart>;

/// The [fields] a Realm started a record with.
final class RealmStart {
  const RealmStart(this.fields, {this.startedAs});

  final List<skir.FieldValue> fields;

  /// The resource it was started as, or null for a record that is none. The
  /// types that its content decides are named after it.
  final skir.ResourceId? startedAs;

  /// The fields the Realm would start [resource] with.
  List<skir.FieldValue> fieldsOf(skir.ResourceId? resource) {
    final before = startedAs;
    if (before == null || resource == null) return fields;
    return [
      for (final field in fields)
        skir.FieldValue.serializer.fromJsonCode(
          skir.FieldValue.serializer
              .toJsonCode(field)
              .replaceAll(jsonEncode(before.value), jsonEncode(resource.value)),
        ),
    ];
  }
}

extension on skir.PreparationTarget {
  skir.ResourceId? get resourceId => switch (this) {
    skir.PreparationTarget_resourceWrapper(:final value) => value.id,
    _ => null,
  };
}

/// How the Realm double prepares values: from how the Realm starts a type, or
/// from the catalog defaults of the saved document.
extension RealmPreparation on AuthoringDocument {
  /// The fields a record of [selection] starts with, where [supplied] wins.
  List<skir.FieldValue> _startingFields(
    skir.TypeSelection selection,
    RealmStarts starts, [
    Iterable<skir.FieldValue> supplied = const [],
    skir.ResourceId? resource,
  ]) {
    final leads = catalog.snapshot.chainInputs.links.any(
      (link) => link.definition == selection.definition,
    );
    final known = {
      if (leads)
        for (final field in catalog.fields(selection))
          if (catalog.namedUse(field.type) case final use?
              when field.template.key == "condition")
            field.template.key: _always(use),
      for (final field
          in starts[selection]?.fieldsOf(resource) ?? const <skir.FieldValue>[])
        field.name: field.value,
      for (final field in supplied) field.name: field.value,
    };
    return [
      for (final field in catalog.fields(selection))
        skir.FieldValue(
          name: field.template.key,
          value:
              known[field.template.key] ??
              field.fallback?.value ??
              _startingValue(field.type, starts),
        ),
    ];
  }

  /// The engine starts every link of a chain without a condition.
  skir.DataValue _always(skir.NamedTypeUse condition) =>
      skir.DataValue.createNamed(
        actualType: condition.member("Value"),
        payload: skir.DataValue.createRecord(
          fields: [
            skir.FieldValue(
              name: "value",
              value: skir.DataValue.wrapBoolean(true),
            ),
          ],
        ),
      );

  /// How a value of [type] starts: a record with the fields it starts with.
  skir.DataValue _startingValue(skir.TypeUse? type, RealmStarts starts) {
    final named = catalog.namedUse(type);
    final started = defaultValue(type);
    if (named == null || started != skir.DataValue.unfilled) return started;
    final form = catalog.published(named.definition)?.definition.representation;
    return switch (form) {
      skir.RepresentationTemplate_recordWrapper() when form.isInstantiable =>
        skir.DataValue.createNamed(
          actualType: named,
          payload: skir.DataValue.createRecord(
            fields: _startingFields(selectionOfUse(named), starts),
          ),
        ),
      _ => started,
    };
  }

  /// The value the Realm double prepares for [request]: what the request
  /// supplies, else how its type starts.
  skir.PreparedValue prepareValue(
    skir.ValuePreparationRequest request, {
    RealmStarts starts = const {},
  }) {
    if (catalog.snapshot.generation != request.catalog) {
      throw StateError("The Realm's catalog changed");
    }
    if (request.target case skir.PreparationTarget_valueWrapper(:final value)) {
      final named = catalog.namedUse(value);
      final prepared = named == null
          ? defaultValue(value)
          : skir.DataValue.createNamed(
              actualType: named,
              payload: skir.DataValue.createRecord(
                fields: _startingFields(selectionOfUse(named), starts),
              ),
            );
      return skir.PreparedValue(
        content: skir.PreparedContent.wrapValue(
          request.suppliedValue ?? prepared,
        ),
        findings: const [],
      );
    }

    return skir.PreparedValue(
      content: skir.PreparedContent.wrapRecord(
        skir.AuthoringRecord(
          types: const [],
          configuration: request.recordSelection,
          fields: _startingFields(
            request.recordSelection,
            starts,
            request.recordSuppliedFields,
            request.target.resourceId,
          ),
        ),
      ),
      findings: const [],
    );
  }

  /// The Realm double's answer to one preparation step: the record with
  /// what the step supplies over how its type starts, asking for every field
  /// still unfilled. Only a resource has the arguments its content computes,
  /// so a record of such a type is refused. Native constructor captures
  /// belong to Realm tests.
  skir.PrepareValueResult prepareStep(
    skir.PreparationOperation operation, {
    RealmStarts starts = const {},
  }) {
    final document = this;
    late skir.PreparationTarget target;
    late skir.AuthoringRecord record;
    switch (operation) {
      case skir.PreparationOperation_startWrapper(:final value):
        if (value.catalog != document.generation) {
          throw StateError("The Realm's catalog changed");
        }
        target = value.target;
        if (target is skir.PreparationTarget_recordWrapper &&
            document.catalog.completeUse(value.recordSelection) == null) {
          return skir.PrepareValueResult.wrapUnavailableError(
            skir.PreparationDraft.defaultInstance,
          );
        }
        record = skir.AuthoringRecord(
          types: const [],
          configuration: value.recordSelection,
          fields: _startingFields(
            value.recordSelection,
            starts,
            value.recordSuppliedFields,
            value.target.resourceId,
          ),
        );
      case skir.PreparationOperation_resumeWrapper(:final value):
        if (value.draft.catalog != document.generation) {
          throw StateError("The Realm's catalog changed");
        }
        target = value.draft.target;
        record = switch (value.draft.content) {
          skir.PreparedContent_recordWrapper(:final value) => value,
          _ => throw StateError(
            "The Realm double prepares record content only",
          ),
        };
        for (final answer in value.answers) {
          record = switch (record.replaceAt(answer.path, answer.value)) {
            PortablePathValue(:final value) => value,
            PortablePathUnavailable(:final message) => throw StateError(
              message,
            ),
          };
        }
      case skir.PreparationOperation_unknown():
        throw StateError("Unknown preparation operation");
    }
    final required = <skir.RequiredInput>[];
    void visit(skir.DataValue value, skir.ValuePath path) {
      if (value.authoredPayload == skir.DataValue.unfilled) {
        final expected = document.catalog.valueTypeAt(
          record.configuration,
          path,
        );
        if (expected != null) {
          required.add(skir.RequiredInput(path: path, expected: expected));
        }
        return;
      }
      for (final field
          in value.authoredRecord?.fields ?? const <skir.FieldValue>[]) {
        visit(
          field.value,
          skir.ValuePath(
            segments: [
              ...path.segments,
              skir.PathSegment.createField(name: field.name),
            ],
          ),
        );
      }
      for (final item in value.authoredItems ?? const <skir.ListItem>[]) {
        visit(
          item.value,
          skir.ValuePath(
            segments: [
              ...path.segments,
              skir.PathSegment.createItem(id: item.id),
            ],
          ),
        );
      }
    }

    visit(
      skir.DataValue.createRecord(fields: record.fields),
      skir.ValuePath(segments: const []),
    );
    final content = skir.PreparedContent.wrapRecord(record);
    if (required.isEmpty) {
      return skir.PrepareValueResult.wrapReady(
        skir.PreparedValue(content: content, findings: const []),
      );
    }
    return skir.PrepareValueResult.wrapNeedsInput(
      skir.PreparationDraft(
        catalog: document.generation,
        target: target,
        content: content,
        requiredInputs: required,
        findings: const [],
      ),
    );
  }
}

/// The answer of a Realm that says each type means what [meanings] holds for it.
skir.ResolveContentTypesResponse contentTypesAre(
  Map<skir.TypeDefinitionId, skir.ContentTypeMeaning> meanings,
) => skir.ResolveContentTypesResponse.createResolved(
  types: [
    for (final MapEntry(key: id, value: meaning) in meanings.entries)
      skir.ResolvedContentType(id: id, meaning: meaning),
  ],
);

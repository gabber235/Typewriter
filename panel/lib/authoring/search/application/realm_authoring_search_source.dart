import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "realm_authoring_search_source.freezed.dart";

const authoringResourceSearchResultType = SearchResultType(
  id: "authoring.resource",
  rowRendererId: "authored.presentation.subject",
  label: "Resource",
);

/// A found resource as [document] holds it, which always has it.
@Freezed(
  copyWith: false,
  map: FreezedMapOptions.none,
  when: FreezedWhenOptions.none,
)
abstract class AuthoringSearchResultPayload
    with _$AuthoringSearchResultPayload {
  const factory AuthoringSearchResultPayload({
    required skir.ResourceId id,
    required AuthoringDocument document,
    required ResourceIssues issues,
    @Default(HostContext.empty) HostContext hostContext,
  }) = _AuthoringSearchResultPayload;

  const AuthoringSearchResultPayload._();

  /// The resource's name from its declared display.
  String get title =>
      document.catalog.appearanceOf(document.resource(id)!).label;

  /// Leaves out [document], which every row of a list holds. A failure report
  /// writes out all rows, so with it one report took gigabytes.
  @override
  String toString() => "AuthoringSearchResultPayload(${id.value})";
}

/// What stands directly in one resource, such as the books of the library: the
/// resources of [types] that belong to [owner].
@immutable
final class SearchPlace {
  const SearchPlace({required this.owner, required this.types});

  final skir.ResourceId owner;
  final Set<skir.TypeDefinitionId> types;

  /// Whether [filter] can tell some of what stands here from the rest. The name
  /// of a thing in it, or the only type there is, cannot.
  bool narrowsBy(
    KeyValueSelectorDefinition filter,
    CheckedEditorCatalog catalog,
  ) {
    if (filter.id == authoringTypeSelectorId) return types.length > 1;
    final around = catalog.ownerFilters[filter.id];
    if (around == null) return true;
    return types.any(
      (type) => catalog
          .scopeSelectors(catalog.beginSelection(type))
          .any((scope) => scope.route.ownerRoot == around),
    );
  }

  /// Those of [types] that count as one of [named], or all without such a
  /// filter.
  Set<skir.TypeDefinitionId> typesOf(
    Set<skir.TypeDefinitionId>? named,
    CheckedEditorCatalog catalog,
  ) => {
    for (final type in types)
      if (named == null ||
          catalog
              .nominalDefinitions(catalog.beginSelection(type))
              .any(named.contains))
        type,
  };

  /// Those of [named] that are part of this place, or its [owner] without such
  /// a filter.
  Set<skir.ResourceId> ownersOf(
    Set<skir.ResourceId>? named,
    AuthoringDocument document,
  ) => named == null
      ? {owner}
      : {
          for (final id in named)
            if (id == owner ||
                document.relations.ownerPath(id).owners.contains(owner))
              id,
        };

  @override
  bool operator ==(Object other) =>
      other is SearchPlace &&
      other.owner == owner &&
      setEquals(other.types, types);

  @override
  int get hashCode => Object.hash(owner, Object.hashAllUnordered(types));
}

/// Finds resources through the Realm, which searches the saved state with this
/// panel's unsaved edits over it.
///
/// The Realm decides which resources are found and their order. The rows show
/// the current working document, so an edit shows at once and a deleted
/// resource goes at once, while the Realm is asked again who belongs in the
/// result. One read is out at a time: an edit made meanwhile lets the running
/// read finish, drops its answer and reads again.
///
/// The Realm answers in ranges of [rangeSize]. The first is read for every
/// query, and any other when a list comes near it. Ranges far from what the
/// list shows are dropped, and read again when it comes back.
///
/// The result is live. Once a list showed it, a change that would move its rows
/// waits with a notice until the person asks for the new order, while values,
/// removals and a new query show at once. [LiveSearchRanges] decides which it is.
final class RealmAuthoringSearchSource
    implements
        SearchSource,
        SearchSelectorCompletionSource,
        CancellableSearchSource,
        RangedSearchSource {
  RealmAuthoringSearchSource({
    required this.ref,
    required this.organizationId,
    required this.realmId,
    this.hostContext = HostContext.empty,
    this.place,
  });

  /// How many resources one read asks for.
  static const rangeSize = 100;

  final Ref ref;
  final skir.RecordId organizationId;
  final skir.RecordId realmId;

  /// Looks only through what stands there, null for the whole Realm.
  final SearchPlace? place;

  /// Host values every hit's presentation may read.
  final HostContext hostContext;

  final _snapshots = StreamController<SearchSourceSnapshot>.broadcast(
    sync: true,
  );
  ProviderSubscription<AsyncValue<AuthoringDocument>>? _working;
  var _disposed = false;

  /// The query to answer; null when nobody waits for one.
  SearchQueryContext? _query;

  /// Identifies the running read; any other read is retired.
  var _turn = 0;
  var _reading = false;

  /// The ranges the list needs; every search starts with the first.
  var _wanted = const {0};

  /// What a list last showed of the found rows; null until it showed any.
  SearchDemand? _shownTo;
  _FoundRows? _found;
  List<String>? _failure;

  OperationWorkspaceCapture? _capture;
  AuthoringDocument? _confirmed;
  ({AuthoringDocument document, ResourceIssues issues})? _judged;

  late final _scope = AuthoringScope(
    organizationId: organizationId,
    realmId: realmId,
  );

  /// Reads the ranges near what the list shows, which stays shown meanwhile. A
  /// running read takes a changed demand along. A failed range is read again
  /// only after the list went away from it and came back.
  @override
  void demand(SearchDemand demand) {
    if (_disposed || _query == null) return;
    if (demand.newOrder) _showNewOrder(demand.kept);
    final found = _found;
    final wanted = found?.live.shown.wantedBy(demand);
    if (found == null || wanted == null) return;
    _shownTo = demand;
    if (setEquals(wanted, _wanted)) return;
    _wanted = wanted;
    if (_reading) return;
    if (found.live.nextRead(wanted) != null) {
      unawaited(_read());
      return;
    }
    final settled = found.settled(wanted, demand);
    if (identical(settled.live.shown, found.live.shown)) return;
    _found = settled;
    _publish();
  }

  /// Shows the new order once the [kept] rows are found in it. Until then the
  /// earlier order stays.
  void _showNewOrder(Set<String> kept) {
    final found = _found;
    if (found == null || !found.live.orderWaits) return;
    final accepted = _FoundRows(found.capture, found.live.accepted(kept));
    // A running read does not know yet that the order was asked for.
    if (_reading || accepted.live.nextRead(_wanted) != null) {
      _found = accepted;
      unawaited(_read());
      return;
    }
    _found = accepted.settled(_wanted, _shownTo);
    _publish();
  }

  @override
  Stream<SearchSourceSnapshot> get snapshots => _snapshots.stream;

  /// Read once, when the search opens.
  @override
  late final List<QuerySelectorDefinition> selectors = switch (_document) {
    null => const [authoringTypeSelector],
    final document => [
      for (final filter in document.catalog.filterSelectors)
        if (place?.narrowsBy(filter, document.catalog) ?? true) filter,
    ],
  };

  @override
  Future<SearchSelectorCompletionResult> completeSelector(
    SearchSelectorCompletionRequest request,
  ) async => switch (_document) {
    final document? => authoringFilterCompletion(
      document.resourceFilterValues(
        request.selectorId,
        SearchQueryContext(
          normalizedQuery: "",
          selectors: request.scope?.selectors ?? const [],
        ),
      ),
      request.partial,
    ),
    null => const SearchSelectorCompletionResult(),
  };

  Map<skir.TypeDefinitionId, String> _typeNames(AuthoringDocument document) => {
    for (final configuration in {
      for (final entry in document.entries.values) entry.content.configuration,
    })
      ...document.catalog.typeNames(configuration),
  };

  /// The types the `type:` filter of [query] asks for; null without one.
  Set<skir.TypeDefinitionId>? _types(
    SearchQueryContext query,
    AuthoringDocument document,
  ) {
    if (!query.hasSelector(authoringTypeSelectorId)) return null;
    final name = query.selectorValues[authoringTypeSelectorId]?.toLowerCase();
    return {
      for (final MapEntry(key: type, value: typeName) in _typeNames(
        document,
      ).entries)
        if (typeName.toLowerCase() == name) type,
    };
  }

  @override
  void initialize(SearchQueryContext context) {
    _working = ref.listen(
      workingAuthoringDocumentProvider(_scope),
      (_, _) => _workingChanged(),
    );
    search(context);
  }

  @override
  void search(SearchQueryContext context) {
    if (_disposed) return;
    cancel();
    _query = context;
    unawaited(_read());
  }

  @override
  void cancel() {
    _turn++;
    _reading = false;
    _query = null;
    _wanted = const {0};
    _shownTo = null;
    _found = null;
    _failure = null;
  }

  void _workingChanged() {
    if (_disposed || _query == null) return;
    // The running read sees the change when its answer arrives.
    if (_reading && _document != null) return _publish();
    unawaited(_read());
  }

  AuthoringDocument? get _document =>
      ref.read(workingAuthoringDocumentProvider(_scope)).value;

  /// Reads until every wanted range is found in the current working state.
  Future<void> _read() async {
    final query = _query!;
    final turn = ++_turn;
    final working = ref.read(workingAuthoringDocumentProvider(_scope));
    if (working.value == null) {
      // The rows were read from a document this panel no longer holds. The
      // next document starts this read again.
      _reading = false;
      _found = null;
      _failure = working.hasError
          ? ["The Realm's resources are unavailable: ${working.error}"]
          : null;
      return _publish();
    }

    _reading = true;
    _failure = null;
    var found = _found;
    OperationWorkspaceCapture? capture;
    var refusals = 0;
    try {
      while (true) {
        final editing = ref.read(realmEditingProvider(_scope));
        capture = null;
        capture = _captureOf(editing);
        if (found == null || !found.capture.sees(capture)) {
          final shown = _found;
          // An edit that was undone meanwhile leaves the shown rows true.
          found = shown != null && shown.capture.sees(capture)
              ? shown
              : _FoundRows(
                  capture,
                  shown?.live.restarted(seen: _shownTo != null) ?? _nothingRead,
                );
        }
        final next = found.live.nextRead(_wanted);
        if (next == null) {
          _found = found.settled(_wanted, _shownTo);
          _reading = false;
          return _publish();
        }
        // Rows of an earlier state stay until the new ones are complete.
        if (_found?.capture.sees(capture) ?? false) _found = found;
        _publish();
        var types = _types(query, capture.document);
        var owners = capture.document.filteredOwners(query);
        if (place case final place?) {
          types = place.typesOf(types, capture.document.catalog);
          owners = place.ownersOf(owners, capture.document);
        }
        if (types != null && types.isEmpty ||
            owners != null && owners.isEmpty) {
          // To the Realm no types mean every type, and no owners everything.
          found = found.answered(
            next,
            skir.CollectionReadRows(rows: const [], total: 0),
          );
          continue;
        }
        final response = await ref
            .read(authoredResourceCommandsProvider(_scope))
            .readCollection(
              _request(
                query,
                capture,
                next,
                types: types ?? const {},
                owners: owners ?? const {},
              ),
            );
        if (turn != _turn) return;
        switch (response) {
          case skir.ReadCollectionResponse_rowsWrapper(:final value):
            found = found.answered(next, value);
          case skir.ReadCollectionResponse_staleObservationErrorWrapper() ||
              skir.ReadCollectionResponse_catalogChangedErrorWrapper():
            if (++refusals == _maxRefusals) {
              return _fail(const [
                "Saved resources changed again during the search",
              ], capture);
            }
            await editing.refreshConfirmed();
            if (turn != _turn) return;
            if (editing.workspace.applying &&
                capture.sees(_captureOf(editing))) {
              // A refresh waits for the running save. Its reply changes the
              // working document, which starts this read again.
              _reading = false;
              return;
            }
          case skir.ReadCollectionResponse_invalidErrorWrapper(:final value):
            return _fail([
              for (final diagnostic in value.diagnostics) diagnostic.message,
            ], capture);
          case skir.ReadCollectionResponse_permissionDeniedErrorWrapper(
            :final value,
          ):
            return _fail([
              for (final diagnostic in value.diagnostics) diagnostic.message,
            ], null);
          case skir.ReadCollectionResponse_internalErrorWrapper():
            return _fail(const [
              "Realm could not complete the search",
            ], capture);
          case skir.ReadCollectionResponse_reportedWrapper() ||
              skir.ReadCollectionResponse_unknown():
            return _fail(const [
              "Realm returned an unknown search response",
            ], capture);
        }
      }
    } on Object catch (error) {
      if (turn != _turn) return;
      // Whoever lost access may not keep any row, whatever state it is of.
      final readable = isAccessRefusal(error) ? null : capture;
      _fail(["Realm search failed: $error"], readable);
    }
  }

  /// The unsaved edits over the saved state, captured once per state, since a
  /// capture compares every resource. A save can change what is saved and leave
  /// the working document as it is.
  OperationWorkspaceCapture _captureOf(RealmEditing editing) {
    final held = _capture;
    final confirmed = editing.workspace.confirmed;
    if (held != null &&
        identical(held.document, editing.document) &&
        identical(_confirmed, confirmed)) {
      return held;
    }
    _confirmed = confirmed;
    return _capture = editing.captureOperationContext();
  }

  skir.ReadCollectionRequest _request(
    SearchQueryContext query,
    OperationWorkspaceCapture capture,
    LiveSearchRead<skir.ResourceId> read, {
    required Set<skir.TypeDefinitionId> types,
    required Set<skir.ResourceId> owners,
  }) => skir.ReadCollectionRequest(
    generation: capture.document.generation,
    context: capture.context,
    source: skir.CollectionReadSource.createResources(
      contexts: owners,
      roots: types,
      target: null,
    ),
    search: query.normalizedQuery,
    range: skir.CollectionReadRange(from: read.from, limit: rangeSize),
    among: read.among,
  );

  /// Ends the read. Rows found in what [capture] saw stay, since only the
  /// range after them is missing; any other rows are of a state that is gone.
  /// Without a [capture] no row stays.
  void _fail(List<String> messages, OperationWorkspaceCapture? capture) {
    if (capture == null || _found?.capture.sees(capture) != true) _found = null;
    _reading = false;
    _failure = messages;
    _publish();
  }

  void _publish() {
    final nodes = _nodes();
    final guidance = _guidance();
    final failure = _failure;
    if (failure != null) {
      return _snapshots.add(
        SearchSourceSnapshot.error(
          nodes: nodes,
          guidance: guidance,
          errorSummaries: [
            for (final (index, message) in failure.indexed)
              SearchErrorSummary(
                id: "realm.authoring.response.$index",
                message: message,
                severity: SearchErrorSeverity.error,
                sourceLabel: "Realm",
              ),
          ],
        ),
      );
    }
    _snapshots.add(
      _reading || _found == null
          ? SearchSourceSnapshot.loading(nodes: nodes, guidance: guidance)
          : SearchSourceSnapshot.ready(nodes: nodes, guidance: guidance),
    );
  }

  List<SearchNode> _nodes() {
    final document = _document;
    final found = _found;
    if (document == null || found == null) return const [];
    final issues = _issuesOf(document);
    return found.live.shown.nodes((id) {
      if (document.entry(id) == null) return null;
      final payload = AuthoringSearchResultPayload(
        id: id,
        document: document,
        issues: issues,
        hostContext: hostContext,
      );
      return SearchNode.result(
        result: SearchResult(
          id: id.value,
          type: authoringResourceSearchResultType,
          payload: payload,
          title: payload.title,
        ),
      );
    });
  }

  ResourceIssues _issuesOf(AuthoringDocument document) {
    final judged = _judged;
    if (judged != null && identical(judged.document, document)) {
      return judged.issues;
    }
    final issues = ResourceIssues.evaluate(document: document);
    _judged = (document: document, issues: issues);
    return issues;
  }

  List<SearchGuidance> _guidance() {
    final live = _found?.live;
    final total = live?.current.total;
    return [
      if (live != null && live.orderWaits)
        const SearchGuidance(
          id: "realm.authoring.order",
          title: "The order of the resources changed",
          visibility: SearchGuidanceVisibility.always,
          offersNewOrder: true,
        ),
      if (total != null && total > rangeSize)
        SearchGuidance(
          id: "realm.authoring.more",
          title: "$total resources",
          description: _failure == null
              ? "Scroll down to see them all"
              : "Scroll away and back to load the missing ones again",
          visibility: SearchGuidanceVisibility.always,
        ),
    ];
  }

  @override
  void dispose() {
    if (_disposed) return;
    cancel();
    _disposed = true;
    _working?.close();
    unawaited(_snapshots.close());
  }
}

/// How often one read may be refused for an older saved state: a refresh
/// answers the first refusal, so a second means the state keeps changing.
const _maxRefusals = 2;

/// The rows of a search as they were read in what [capture] saw.
final class _FoundRows {
  const _FoundRows(this.capture, this.live);

  final OperationWorkspaceCapture capture;
  final LiveSearchRanges<skir.ResourceId> live;

  _FoundRows answered(
    LiveSearchRead<skir.ResourceId> read,
    skir.CollectionReadRows answer,
  ) => _FoundRows(
    capture,
    live.answered(read, [
      for (final row in answer.rows)
        skir.ResourceId(
          value:
              row.key.authoredString ??
              (throw StateError("A found row has no resource identity")),
        ),
    ], total: answer.total),
  );

  _FoundRows settled(Set<int> wanted, SearchDemand? demand) =>
      _FoundRows(capture, live.settled(wanted, demand: demand));
}

const _nothingRead = LiveSearchRanges<skir.ResourceId>(
  SearchRanges(
    size: RealmAuthoringSearchSource.rangeSize,
    gapId: "realm.authoring.gap",
    idOf: _resultId,
  ),
  namesAtOnce: RealmAuthoringSearchSource.rangeSize,
);

String _resultId(skir.ResourceId id) => id.value;

extension on OperationWorkspaceCapture {
  /// Whether [other] holds the same saved state and unsaved edits.
  bool sees(OperationWorkspaceCapture other) =>
      identical(this, other) ||
      (document.generation == other.document.generation &&
          context == other.context);
}

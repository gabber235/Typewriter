part of "../portable_presentation_renderer.dart";

/// Searches the resources one link can select. The Realm decides which those
/// are and their order. This panel adds how the counterpart of each can be
/// written, read from the current working document, so one target can give
/// several rows and a row can be shown without being available. A gap counts
/// targets, since only a target that was read tells how many rows it gives.
final class _LinkTargetSearchSource
    implements SearchSource, CancellableSearchSource, RangedSearchSource {
  _LinkTargetSearchSource({
    required this.scope,
    required this.host,
    required this.control,
    required this.location,
  });

  final PortablePresentationScope scope;
  final PortableLinkHost host;
  final skir.LinkControl control;
  final skir.ValueLocation location;

  final _snapshots = StreamController<SearchSourceSnapshot>.broadcast(
    sync: true,
  );
  PortableLinkTargets? _targets;

  /// The row ID in the found targets by the ID of each shown choice.
  Map<String, String> _targetRows = const {};

  /// Why the last chosen row was not linked.
  String? _refusal;
  var _disposed = false;

  @override
  Stream<SearchSourceSnapshot> get snapshots => _snapshots.stream;

  @override
  List<QuerySelectorDefinition> get selectors => const [];

  @override
  void initialize(SearchQueryContext context) {
    _targets = host.openLinkTargets(location, collection: _collection)
      ?..addListener(_publish);
    search(context);
  }

  @override
  void search(SearchQueryContext context) {
    if (_disposed) return;
    _refusal = null;
    final targets = _targets;
    if (targets == null || _choicesOf(const []).reason != null) {
      targets?.cancel();
      return _publish();
    }
    targets.search(context.normalizedQuery);
  }

  @override
  void cancel() => _targets?.cancel();

  @override
  void demand(SearchDemand demand) => _targets?.demand(
    SearchDemand(
      visible: _targetRowsOf(demand.visible),
      kept: _targetRowsOf(demand.kept),
      newOrder: demand.newOrder,
    ),
  );

  /// A gap has no choice and keeps its ID.
  Set<String> _targetRowsOf(Set<String> shown) => {
    for (final id in shown) _targetRows[id] ?? id,
  };

  /// Returns [choice] as the current state still offers it. Otherwise it is
  /// null, and the results say why.
  Future<_AuthoredLinkChoice?> confirm(_AuthoredLinkChoice choice) async {
    String refusal;
    try {
      if (await _targets!.stillOffers(choice.target.resource)) {
        final current = _choicesOf([choice.target.resource]).choices
            .where((candidate) => candidate.id == choice.id)
            .firstOrNull;
        if (current != null && current.disabledReason == null) return current;
      }
      refusal = "${choice.label} can no longer be linked here";
    } on Object catch (error) {
      refusal = "${choice.label} could not be confirmed: $error";
    }
    if (_disposed) return null;
    _refusal = refusal;
    _publish();
    return null;
  }

  /// The collection [control] names, as its presentation publishes it.
  skir.PublishedCollection? get _collection => switch ((
    control.sourceId,
    scope.material,
  )) {
    (final sourceId?, final material?) => material.collectionNamed(sourceId),
    _ => null,
  };

  /// How the link can be made to each of [found]. A [reason] tells a person why
  /// the link can be made to nothing yet, and a [problem] what went wrong.
  ({List<_AuthoredLinkChoice> choices, String? reason, String? problem})
  _choicesOf(List<skir.ResourceId> found) {
    final plans = host.planLink(
      location,
      targets: found,
      context: scope.invocation,
    );
    switch (plans) {
      case PortableLinkPlanUnavailable(:final message):
        return (choices: const [], reason: message, problem: null);
      case PortableLinkPlanReady():
        return _plannedChoices(plans, found);
    }
  }

  ({List<_AuthoredLinkChoice> choices, String? reason, String? problem})
  _plannedChoices(PortableLinkPlanReady plans, List<skir.ResourceId> found) {
    final current = scope.queries == null
        ? scope
        : scope.copyWith(
            queries: scope.host!.document.queries,
            reads: null,
          );
    Map<skir.ResourceId, _AuthoredCollectionRow>? rows;
    if (control.sourceId case final sourceId?) {
      final collection = _authoredCollection(
        sourceId,
        current,
        among: found.toSet(),
      );
      if (collection.problem case final problem?) {
        return (choices: const [], reason: null, problem: problem);
      }
      rows = {for (final row in collection.rows) row.resource: row};
    }
    return (
      choices: _authoredLinkChoices(
        plans: plans,
        scope: current,
        host: host,
        rows: rows,
      ),
      reason: null,
      problem: null,
    );
  }

  SearchNode _choiceNode(_AuthoredLinkChoice choice) => SearchNode.result(
    result: SearchResult(
      id: choice.id,
      type: referencePickerResultType,
      payload: choice,
      title: choice.label,
      subtitle: [choice.typeLabel, ...choice.details].join(". "),
    ),
  );

  void _publish() {
    if (_disposed) return;
    final targets = _targets;
    final rows = [
      ...?targets?.ranges.nodes(
        (target) => SearchNode.result(
          result: SearchResult(
            id: target.value,
            type: referencePickerResultType,
            payload: target,
          ),
        ),
      ),
    ];
    final offered = _choicesOf([
      for (final row in rows)
        if (row case SearchResultNode(:final result))
          result.payload as skir.ResourceId,
    ]);
    final choices = offered.choices.groupListsBy(
      (choice) => choice.target.resource,
    );
    _targetRows = {
      for (final choice in offered.choices)
        choice.id: choice.target.resource.value,
    };
    final problems = [
      if (targets == null)
        "Linked resources cannot be searched without the Realm",
      ?targets?.failure,
      ?offered.problem,
      ?_refusal,
    ];
    _snapshots.add(
      SearchSourceSnapshot(
        status: problems.isNotEmpty
            ? SearchSourceStatus.error
            : targets!.reading
            ? SearchSourceStatus.loading
            : SearchSourceStatus.ready,
        nodes: [
          if (offered.problem == null &&
              offered.reason == null &&
              rows.isNotEmpty)
            SearchNode.section(
              id: "authoring.link.choices",
              title: "Available resources",
              children: [
                for (final row in rows)
                  if (row case SearchResultNode(:final result))
                    for (final choice in choices[result.payload] ?? const [])
                      _choiceNode(choice)
                  else
                    row,
              ],
            ),
        ],
        errorSummaries: [
          for (final (index, message) in problems.indexed)
            SearchErrorSummary(
              id: "authoring.link.problem.$index",
              message: message,
              severity: SearchErrorSeverity.error,
              sourceLabel: "Linked resource",
            ),
        ],
        guidance: [
          if (offered.reason case final reason?)
            SearchGuidance(
              id: "authoring.link.reason",
              title: "Nothing to choose here",
              description: reason,
              visibility: SearchGuidanceVisibility.always,
            ),
          if (control.candidatePolicy case final policy?)
            SearchGuidance(
              id: "authoring.link.candidate_policy",
              title: "Candidate policy",
              description: policy.value,
              visibility: SearchGuidanceVisibility.always,
            ),
          if (targets?.orderWaits ?? false)
            const SearchGuidance(
              id: "authoring.link.order",
              title: "The order of the resources changed",
              visibility: SearchGuidanceVisibility.always,
              offersNewOrder: true,
            ),
          if (targets?.ranges case SearchRanges(:final total?, :final size)
              when total > size)
            SearchGuidance(
              id: "authoring.link.more",
              title: "$total resources",
              description: targets?.failure == null
                  ? "Scroll down to see them all"
                  : "Scroll away and back to load the missing ones again",
              visibility: SearchGuidanceVisibility.always,
            ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _targets?.dispose();
    unawaited(_snapshots.close());
  }
}

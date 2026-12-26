import "package:typewriter_panel/typewriter_panel.dart";

// ignore_for_file: prefer_initializing_formals

/// Owns one search session and its surface state.
///
/// [SourceController] parses input and owns the source lifetime. This owner
/// projects scope visibility over that source tree, retaining selection and
/// preview only for result identities still present. Selection here belongs to
/// this search session and is independent of the panel resource selection.
///
/// Activations can complete a picker or dispatch a command. Commands resolve
/// their target from the current tree and delegate execution to
/// [CommandController]. User query changes during execution are retained and
/// take precedence over a command supplied replacement query. Disposal releases
/// the source, command controller and dependency listeners.
class SearchController<T> extends ChangeNotifier
    implements SearchCommandDispatcher {
  SearchController({
    required SearchSession<T> session,
    required List<QuerySelectorDefinition> baseSelectors,
    SearchPromptHost prompts = const UnsupportedSearchPromptHost(),
    List<SearchHostEffectExecutor<SearchHostEffect>> hostEffectExecutors =
        const [],
    FutureOr<void> Function()? onCloseRequested,
    FutureOr<void> Function(T value)? onCompleted,
  }) : _session = session,
       _prompts = prompts,
       _onCloseRequested = onCloseRequested,
       _onCompleted = onCompleted {
    _commands = _indexCommands(session.interaction.commands);
    _commandController = CommandController(
      effectCallback: _onCommandEffect,
      prompts: prompts,
      hostEffectExecutors: hostEffectExecutors,
    );
    // Last, since this starts the source and nothing may fail after it.
    _sourceController = SourceController(
      source: session.source,
      baseSelectors: baseSelectors,
      initialQuery: session.initialQuery,
    );

    _dependencies = {
      ...session.scope.dependencies,
      ...session.interaction.activation.dependencies,
      for (final command in session.interaction.commands)
        ...command.dependencies,
    };
    for (final dependency in _dependencies) {
      dependency.addListener(_onInteractionChange);
    }
    _sourceController.addListener(_onSourceChange);
    _commandController.addListener(_onCommandChange);
    _projectSourceSnapshot();
  }

  final SearchSession<T> _session;
  final SearchPromptHost _prompts;
  final FutureOr<void> Function()? _onCloseRequested;
  final FutureOr<void> Function(T value)? _onCompleted;

  late final SourceController _sourceController;
  late final CommandController _commandController;
  late final Map<SearchCommandId, SearchCommand> _commands;
  late final Set<Listenable> _dependencies;

  SearchSourceSnapshot _snapshot = SearchSourceSnapshot.idle();
  SearchSourceSnapshot get snapshot => _snapshot;
  List<QuerySelectorDefinition> get selectors => _sourceController.selectors;
  String get query => _sourceController.query;
  SearchQueryContext get queryContext => _sourceController.queryContext;
  List<QueryParseIssue> get validationIssues =>
      _sourceController.validationIssues;
  SearchSelectionMode get selectionMode => _session.interaction.selectionMode;
  SearchCommandExecutionState get commandState => _commandController.state;
  bool get activationRunning => _activationRunning;
  bool get isBusy => activationRunning || commandState is SearchCommandRunning;

  SearchCommand? command(SearchCommandId id) => _commands[id];

  Future<SearchSelectorCompletionResult> completeSelector(
    SearchSelectorCompletionRequest request,
  ) => _sourceController.completeSelector(request);

  List<SearchResult> _selectedResults = const [];
  List<SearchResult> get selectedResults => _selectedResults;

  final Set<String> _selectedIds = {};
  List<String> get selectedIds => List.unmodifiable(_selectedIds);
  int get selectedCount => _selectedIds.length;

  bool isSelected(String id) => _selectedIds.contains(id);

  List<ResolvedSearchCommand> commandsFor(SearchResult result) {
    final target = _targetFor(result);
    return _session.interaction.commands
        .map(
          (command) => ResolvedSearchCommand(
            command: command,
            state: command.evaluate(target),
          ),
        )
        .where((resolved) => resolved.state is! SearchCommandHidden)
        .sorted(
          (left, right) => right.command.presentation.priority.compareTo(
            left.command.presentation.priority,
          ),
        );
  }

  /// The command that activating [result] runs, null when activating it does
  /// something else.
  ResolvedSearchCommand? primaryCommandFor(SearchResult result) {
    final id = _session.interaction.activation.commandFor(result);
    if (id == null) return null;
    return commandsFor(result)
        .firstWhereOrNull((resolved) => resolved.command.id == id);
  }

  /// What activating [result] does, for the button or key that does it.
  String verbFor(SearchResult result) =>
      primaryCommandFor(result)?.command.presentation.label ?? "Choose";

  /// The commands of [result] besides the one that activating it runs.
  List<ResolvedSearchCommand> secondaryCommandsFor(SearchResult result) {
    final primary = _session.interaction.activation.commandFor(result);
    return [
      for (final resolved in commandsFor(result))
        if (resolved.command.id != primary) resolved,
    ];
  }

  /// Completes once the last command and all its effects are done.
  Future<void> get outcomeApplied => _commandController.outcomeApplied;

  /// Whether the last command is done and its effects still run.
  bool get isApplyingOutcome => _commandController.isApplyingOutcome;

  SearchActivationState activationState(SearchResult result) {
    return _session.interaction.activation.evaluate(
      SearchActivationEvaluationContext(query: queryContext, commands: this),
      result,
    );
  }

  var _activationRunning = false;

  Future<void> activate(SearchResult result) async {
    if (isBusy || activationState(result) is! SearchActivationEnabled) return;
    _activationRunning = true;
    notifyListeners();
    try {
      final outcome = await _session.interaction.activation.activate(
        SearchActivationContext(
          prompts: _prompts,
          commands: this,
          query: queryContext,
        ),
        result,
      );
      if (_disposed) return;
      switch (outcome) {
        case SearchActivationComplete(:final value):
          await _onCompleted?.call(value);
        case SearchActivationCommand(:final id):
          executeCommand(id, resultId: result.id);
        case SearchActivationKeepOpen() || SearchActivationCancelled():
      }
    } on Object catch (error, stackTrace) {
      debugPrint(error.toString());
      debugPrint(stackTrace.toString());
    } finally {
      _activationRunning = false;
      if (!_disposed) notifyListeners();
    }
  }

  @override
  ResolvedSearchCommand? resolveCommand(
    SearchCommandId id,
    SearchResult result,
  ) {
    final command = _commands[id];
    if (command == null) return null;
    return ResolvedSearchCommand(
      command: command,
      state: command.evaluate(_targetFor(result)),
    );
  }

  @override
  SearchCommandSubmitResult executeCommand(
    SearchCommandId id, {
    String? resultId,
  }) {
    final command = _commands[id];
    if (command == null) return SearchCommandSubmitResult.commandNotFound;
    final target = _currentTarget(resultId);
    if (target == null) return SearchCommandSubmitResult.invalidSelection;
    return _commandController.execute(command, target);
  }

  SearchCommandTarget _targetFor(SearchResult primary) {
    final selection =
        _selectedIds.length > 1 && _selectedIds.contains(primary.id)
        ? _selectedResults
        : [primary];
    return SearchCommandTarget(
      primary: primary,
      selection: selection,
      query: queryContext,
    );
  }

  SearchCommandTarget? _currentTarget(String? resultId) {
    final ids = resultId == null
        ? _selectedIds.toSet()
        : _selectedIds.contains(resultId)
        ? _selectedIds.toSet()
        : {resultId};
    if (ids.isEmpty) return null;
    final results = snapshot.nodes.findResults(ids);
    if (results.length != ids.length) return null;
    final primary = resultId == null
        ? results.first
        : results.firstWhereOrNull((result) => result.id == resultId);
    if (primary == null) return null;
    return SearchCommandTarget(
      primary: primary,
      selection: results,
      query: queryContext,
    );
  }

  void toggleSelected(String id, {bool? isMultiSelect}) {
    final selected = isSelected(id);
    final multiSelect =
        selectionMode == SearchSelectionMode.multiple &&
        (isMultiSelect ?? HeldCommands.selectMore.isHeld);
    switch ((selected, multiSelect)) {
      case (true, true):
        _selectedIds.remove(id);
      case (true, false):
        if (_selectedIds.length > 1) {
          _selectedIds
            ..clear()
            ..add(id);
        } else {
          _selectedIds.clear();
        }
      case (false, true):
        _selectedIds.add(id);
      case (false, false):
        _selectedIds
          ..clear()
          ..add(id);
    }
    _syncSelectedResults();
    notifyListeners();
  }

  final Set<String> _collapsedSectionIds = {};
  List<String> get collapsedSectionIds =>
      List.unmodifiable(_collapsedSectionIds);

  bool isCollapsed(String id) =>
      id != openedSectionId && _collapsedSectionIds.contains(id);

  void toggleSection(String id) {
    if (!_collapsedSectionIds.remove(id)) {
      _collapsedSectionIds.add(id);
    }
    notifyListeners();
  }

  /// The top level section shown on its own, or null while every group shows.
  ///
  /// It is a view on the same results: the query, the selection and what the
  /// sources read stay as they are. The section stays open for other queries.
  String? get openedSectionId => _openedSection?.id;

  /// The opened section without its results, to name it while a query finds
  /// none of them.
  SearchSectionNode? _openedSection;

  /// The part of the results to show: the opened section, or everything.
  List<SearchNode> get shownNodes => _shownNodes;
  List<SearchNode> _shownNodes = const [];

  /// Shows only the top level section [id].
  void openSection(String id) {
    final section = _topLevelSection(id);
    if (section == null) return;
    _openedSection = section.copyWith(children: const []);
    _projectShownNodes();
    // A result that is hidden now must not be opened by accident.
    if (_currentPreview case final preview?
        when _shownNodes.findResults({preview.id}).isEmpty) {
      _currentPreview = null;
    }
    notifyListeners();
  }

  /// Shows every group again.
  void closeSection() {
    if (_openedSection == null) return;
    _openedSection = null;
    _projectShownNodes();
    notifyListeners();
  }

  SearchSectionNode? _topLevelSection(String id) => snapshot.nodes
      .whereType<SearchSectionNode>()
      .firstWhereOrNull((section) => section.id == id);

  void _projectShownNodes() {
    final opened = _openedSection;
    _shownNodes = opened == null
        ? snapshot.nodes
        : [_topLevelSection(opened.id) ?? opened];
  }

  SearchResult? _currentPreview;
  SearchResult? get currentPreview => _currentPreview;

  void preview(SearchResult? result) {
    if (_currentPreview?.id == result?.id && _currentPreview == result) return;
    _currentPreview = result;
    notifyListeners();
  }

  /// The shown results that are not in a closed section, top down.
  List<SearchResult> get visibleResults => [..._visibleResultsOf(shownNodes)];

  Iterable<SearchResult> _visibleResultsOf(List<SearchNode> nodes) sync* {
    for (final node in nodes) {
      switch (node) {
        case SearchResultNode(:final result):
          yield result;
        case SearchSectionNode(:final id, :final children):
          if (!isCollapsed(id)) yield* _visibleResultsOf(children);
        case SearchGapNode():
      }
    }
  }

  /// The result that submitting the query activates.
  SearchResult? get submitTarget {
    if (_currentPreview case final preview?) return preview;
    final visible = visibleResults;
    return visible.firstWhereOrNull((result) => isSelected(result.id)) ??
        visible.firstOrNull;
  }

  /// Highlights the result [step] places from the [submitTarget].
  void walk(int step) {
    final visible = visibleResults;
    if (visible.isEmpty) return;
    final target = submitTarget;
    final at = visible.indexWhere((result) => result.id == target?.id);
    preview(visible[(at + step).clamp(0, visible.length - 1)]);
  }

  void refresh() => _sourceController.triggerQuery();

  /// Tells the source that the results and gaps with [visible] IDs are on
  /// screen. Selected and previewed results are asked for as well, so they do
  /// not lose that state by being scrolled away.
  void showRows(Set<String> visible) {
    _visibleRows = visible;
    _demand();
  }

  Set<String> _visibleRows = const {};

  /// The notice of a source that holds back a new order of its results.
  SearchGuidance? get newOrderNotice =>
      snapshot.guidance.firstWhereOrNull((guidance) => guidance.offersNewOrder);

  /// Lets the results take the order a source holds back. Selects and activates
  /// nothing.
  void showNewOrder() {
    if (newOrderNotice == null) return;
    _newOrderAskedFor = query;
    _demand(newOrder: true);
  }

  /// The query whose results were asked to take their new order.
  String? _newOrderAskedFor;

  /// How often the results took the order that was asked for. A list follows
  /// the result it was at when this changes.
  int get acceptedOrders => _acceptedOrders;
  var _acceptedOrders = 0;

  void _demand({bool newOrder = false}) => _sourceController.source.demandRange(
    SearchDemand(
      visible: _visibleRows,
      kept: {..._selectedIds, ?_currentPreview?.id},
      newOrder: newOrder,
    ),
  );

  String? _queryPending;
  var _userPendingQueryAppliedAfterCommand = false;

  void updateQuery(String query) {
    if (commandState is SearchCommandRunning) {
      _queryPending = query;
      return;
    }
    _sourceController.updateQuery(query);
    _projectSourceSnapshot();
  }

  void close() => unawaited(Future.sync(() => _onCloseRequested?.call()));
  bool get canClose => _onCloseRequested != null;

  void _onSourceChange() {
    _projectSourceSnapshot();
    notifyListeners();
  }

  void _onInteractionChange() {
    _projectSourceSnapshot();
    notifyListeners();
  }

  void _projectSourceSnapshot() {
    final sourceSnapshot = _sourceController.snapshot;
    _snapshot = sourceSnapshot.copyWith(
      nodes: _projectNodes(sourceSnapshot.nodes),
    );
    _projectShownNodes();
    _cleanupState();
    _syncSelectedResults();
    if (_newOrderAskedFor != null && newOrderNotice == null) {
      if (_newOrderAskedFor == query) _acceptedOrders++;
      _newOrderAskedFor = null;
    }
  }

  List<SearchNode> _projectNodes(List<SearchNode> nodes) {
    final projected = <SearchNode>[];
    for (final node in nodes) {
      switch (node) {
        case SearchResultNode(:final result):
          if (_session.scope.evaluate(result, queryContext)
              case SearchResultVisible()) {
            projected.add(node);
          }
        case SearchSectionNode():
          final children = _projectNodes(node.children);
          if (children.isNotEmpty || node.children.isEmpty) {
            projected.add(node.copyWith(children: children));
          }
        case SearchGapNode():
          projected.add(node);
      }
    }
    return List.unmodifiable(projected);
  }

  void _syncSelectedResults() {
    _selectedResults = List.unmodifiable(
      snapshot.nodes.findResults(_selectedIds),
    );
  }

  void _cleanupState() {
    final oldPreviewId = _currentPreview?.id;
    _currentPreview = null;
    final remainingSelectedIds = _selectedIds.toSet();

    for (final node in snapshot.nodes.walk()) {
      if (node case SearchResultNode(:final result)) {
        remainingSelectedIds.remove(result.id);
        if (result.id == oldPreviewId) _currentPreview = result;
      }
    }
    _selectedIds.removeAll(remainingSelectedIds);
  }

  void _onCommandChange() {
    if (_queryPending != null && commandState is! SearchCommandRunning) {
      final pendingQuery = _queryPending!;
      _queryPending = null;
      _userPendingQueryAppliedAfterCommand = true;
      updateQuery(pendingQuery);
    }
    notifyListeners();
  }

  Future<void> _onCommandEffect(SearchSurfaceEffect effect) async {
    switch (effect) {
      case SearchSurfaceUpdateQuery(:final updateQuery):
        if (_queryPending != null || _userPendingQueryAppliedAfterCommand) {
          _userPendingQueryAppliedAfterCommand = false;
          return;
        }
        _sourceController.updateQuery(updateQuery);
      case SearchSurfaceRefresh():
        _userPendingQueryAppliedAfterCommand = false;
        _sourceController.triggerQuery();
      case SearchSurfaceClose():
        _userPendingQueryAppliedAfterCommand = false;
        await _onCloseRequested?.call();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    for (final dependency in _dependencies) {
      dependency.removeListener(_onInteractionChange);
    }
    _sourceController.removeListener(_onSourceChange);
    _commandController.removeListener(_onCommandChange);
    _sourceController.dispose();
    _commandController.dispose();
    super.dispose();
  }

  var _disposed = false;
}

Map<SearchCommandId, SearchCommand> _indexCommands(
  List<SearchCommand> commands,
) {
  final indexed = <SearchCommandId, SearchCommand>{};
  for (final command in commands) {
    if (indexed.containsKey(command.id)) {
      throw ArgumentError.value(
        commands,
        "commands",
        "Duplicate search command ID ${command.id.value}.",
      );
    }
    indexed[command.id] = command;
  }
  return Map.unmodifiable(indexed);
}

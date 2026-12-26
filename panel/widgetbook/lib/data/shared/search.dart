/// The search results the search stories show, and a source serving them in
/// each display state a story knob picks.
library;

import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";

const mockPageSearchResultType = SearchResultType(
  id: "page",
  rowRendererId: "mockPageRow",
  label: "Page",
);

const mockEntrySearchResultType = SearchResultType(
  id: "entry",
  rowRendererId: "mockEntryRow",
  label: "Entry",
);

const mockElementDefinitionSearchResultType = SearchResultType(
  id: "elementDefinition",
  rowRendererId: "mockElementDefinitionRow",
  label: "Element definition",
);

const mockBookSearchResultType = SearchResultType(
  id: "book",
  rowRendererId: "mockBookRow",
  label: "Book",
);

const mockTagSearchResultType = SearchResultType(
  id: "tag",
  rowRendererId: "mockTagRow",
  label: "Tag",
);

enum MockSearchDisplayState { ready, loading, error }

/// What a sample result is about: its [name], and by the ID of each filter that
/// applies to it the value it has.
@immutable
final class MockSample {
  const MockSample(this.name, this.facts);

  final String name;
  final Map<String, String> facts;

  bool has(SearchParsedSelector selector) {
    final value = selector.value?.toLowerCase();
    if (value == null || value.isEmpty) return true;
    return facts[selector.selectorId]?.toLowerCase() == value;
  }

  bool fits(SearchSelectorExpression expression) => switch (expression) {
    SearchSelectorLeafExpression(:final selector) => has(selector),
    SearchSelectorBinaryExpression(
      :final operator,
      :final left,
      :final right,
    ) =>
      switch (operator) {
        SearchSelectorOperator.and => fits(left) && fits(right),
        SearchSelectorOperator.or => fits(left) || fits(right),
      },
    SearchSelectorNotExpression(:final expression) => !fits(expression),
  };

  @override
  String toString() => [name, ...facts.values].join(" ");
}

/// Searches [nodes], whose payloads are [MockSample]s.
final class MockSearchSource
    implements SearchSource, SearchSelectorCompletionSource {
  MockSearchSource({
    this.state = MockSearchDisplayState.ready,
    this.sourceSelectors = const [],
    this.nodes = const [],
    this.guidance = const [],
    this.errorSummaries = const [],
    this.searchDelay = Duration.zero,
  });

  final MockSearchDisplayState state;
  final List<QuerySelectorDefinition> sourceSelectors;
  List<SearchNode> nodes;
  final List<SearchGuidance> guidance;
  final List<SearchErrorSummary> errorSummaries;
  final Duration searchDelay;

  final _snapshots = StreamController<SearchSourceSnapshot>.broadcast(
    sync: true,
  );
  Timer? _searchTimer;

  @override
  Stream<SearchSourceSnapshot> get snapshots => _snapshots.stream;

  @override
  List<QuerySelectorDefinition> get selectors => sourceSelectors;

  @override
  void initialize(SearchQueryContext context) {
    scheduleMicrotask(() {
      if (_snapshots.isClosed) return;
      _snapshots.add(_snapshotForState(_filterNodes(context)));
    });
  }

  @override
  void search(SearchQueryContext context) {
    _searchTimer?.cancel();
    if (searchDelay == Duration.zero) {
      _emitSearchResult(context);
      return;
    }
    _snapshots.add(SearchSourceSnapshot.loading(guidance: guidance));
    _searchTimer = Timer(searchDelay, () => _emitSearchResult(context));
  }

  void _emitSearchResult(SearchQueryContext context) {
    if (_snapshots.isClosed) return;
    _snapshots.add(_snapshotForState(_filterNodes(context)));
  }

  SearchSourceSnapshot _snapshotForState(List<SearchNode> nextNodes) {
    return switch (state) {
      MockSearchDisplayState.ready => SearchSourceSnapshot.ready(
        nodes: nextNodes,
        guidance: guidance,
      ),
      MockSearchDisplayState.loading => SearchSourceSnapshot.loading(
        nodes: nextNodes,
        guidance: guidance,
      ),
      MockSearchDisplayState.error => SearchSourceSnapshot.error(
        nodes: nextNodes,
        guidance: guidance,
        errorSummaries: errorSummaries.isEmpty
            ? const [
                SearchErrorSummary(
                  id: "mockError",
                  message: "Search source failed",
                  severity: SearchErrorSeverity.error,
                  sourceLabel: "Mock source",
                ),
              ]
            : errorSummaries,
      ),
    };
  }

  List<SearchNode> _filterNodes(SearchQueryContext context) {
    final query = context.normalizedQuery.trim().toLowerCase();
    if (query.isEmpty && context.selectors.isEmpty) return nodes;
    return nodes
        .map(
          (node) => _filterNode(
            node,
            query,
            context.selectors,
            context.selectorExpression,
          ),
        )
        .nonNulls
        .toList();
  }

  SearchNode? _filterNode(
    SearchNode node,
    String query,
    List<SearchParsedSelector> selectors,
    SearchSelectorExpression? selectorExpression,
  ) {
    return switch (node) {
      SearchSectionNode(
        :final id,
        :final title,
        :final subtitle,
        :final children,
      ) =>
        _filterSection(
          id,
          title,
          subtitle,
          children,
          query,
          selectors,
          selectorExpression,
        ),
      SearchResultNode(:final result) =>
        _matches(result, query, selectors, selectorExpression) ? node : null,
      SearchGapNode() => node,
    };
  }

  SearchNode? _filterSection(
    String id,
    String title,
    String? subtitle,
    List<SearchNode> children,
    String query,
    List<SearchParsedSelector> selectors,
    SearchSelectorExpression? selectorExpression,
  ) {
    final filtered = children
        .map((node) => _filterNode(node, query, selectors, selectorExpression))
        .nonNulls
        .toList();
    if (filtered.isEmpty) return null;
    return SearchNode.section(
      id: id,
      title: title,
      subtitle: subtitle,
      children: filtered,
    );
  }

  bool _matches(
    SearchResult result,
    String query,
    List<SearchParsedSelector> selectors,
    SearchSelectorExpression? selectorExpression,
  ) {
    final haystack = _searchableValuesForResult(result).join(" ").toLowerCase();
    final sample = result.payload as MockSample;
    return query.split(RegExp(r"\s+")).every(haystack.contains) &&
        (selectorExpression == null
            ? selectors.every(sample.has)
            : sample.fits(selectorExpression));
  }

  /// The values that results fitting the other filters of the query have.
  @override
  Future<SearchSelectorCompletionResult> completeSelector(
    SearchSelectorCompletionRequest request,
  ) async {
    final SearchSelectorCompletionRequest(:selectorId, :partial, :scope) =
        request;
    final values = nodes
        .walk()
        .whereType<SearchResultNode>()
        .map((node) => node.result.payload as MockSample)
        .where((sample) => scope == null || sample.fits(scope))
        .map((sample) => sample.facts[selectorId])
        .nonNulls
        .where((value) => value.toLowerCase().contains(partial.toLowerCase()))
        .toSet();
    return SearchSelectorCompletionResult(
      values: values.sorted(),
      exhaustive: true,
    );
  }

  /// Puts [result] in the place of the one with its ID. The next search finds
  /// it.
  void replace(SearchResult result) {
    SearchNode replaced(SearchNode node) => switch (node) {
      SearchSectionNode(:final children) => node.copyWith(
        children: children.map(replaced).toList(),
      ),
      SearchResultNode(result: SearchResult(:final id)) when id == result.id =>
        SearchNode.result(result: result),
      _ => node,
    };
    nodes = nodes.map(replaced).toList();
  }

  @override
  void dispose() {
    _searchTimer?.cancel();
    unawaited(_snapshots.close());
  }
}

Iterable<String> _searchableValuesForResult(SearchResult result) sync* {
  yield result.id;
  yield result.type.id;
  if (result.type.label case final label?) yield label;
  if (result.title case final title?) yield title;
  if (result.subtitle case final subtitle?) yield subtitle;
  yield result.payload.toString();
}

/// A single selection [searchSession] over [source], as the stories show it.
/// The first of [commands] is what a result opens with.
SearchSession<void> mockSearchSession(
  SearchSource source, {
  List<SearchCommand> commands = const [],
}) => searchSession(
  source,
  selectionMode: SearchSelectionMode.single,
  commands: commands,
);

/// The filters of the sample data. The values of each depend on the rest of the
/// query.
final List<QuerySelectorDefinition> mockSampleSelectors = [
  for (final (id, description) in const [
    ("kind", "What you want to find"),
    ("in", "Pages and entries in a book"),
    ("page", "Entries on a page"),
    ("type", "The type of an entry"),
    ("category", "What a group of entry types is about"),
    ("tag", "Entries with a tag"),
    ("name", "One page, book, tag or entry by its full name"),
    ("speaker", "Entries spoken by a character"),
    ("chapter", "Pages in a chapter"),
  ])
    KeyValueSelectorDefinition(
      id: id,
      key: "$id:",
      description: description,
      value: const QuerySelectorValue.sourceBacked(),
    ),
];

MockSearchSource mockMixedGlobalSearchSource({
  MockSearchDisplayState state = MockSearchDisplayState.ready,
  bool hasData = true,
  bool includeGuidance = false,
  List<QuerySelectorDefinition> selectors = const [],
  Duration searchDelay = Duration.zero,
}) => MockSearchSource(
  state: state,
  sourceSelectors: selectors,
  searchDelay: searchDelay,
  guidance: includeGuidance
      ? const [
          SearchGuidance(
            id: "widgetbook.search.help",
            title: "Search resources by name",
          ),
        ]
      : const [],
  nodes: hasData
      ? [
          _section("Books", [
            for (final name in ["Story book", "Coastal Tales"])
              _sample(mockBookSearchResultType, name, "Book"),
          ]),
          _section("Tags", [
            for (final name in ["Quest", "Main story"])
              _sample(mockTagSearchResultType, name, "Tag"),
          ]),
          _section("Pages", _samplePages.values),
          _section("Entries", _sampleEntries),
        ]
      : const [],
);

/// What can be done with a result of [source]: opening it, moving an entry to
/// another page and copying a name. Copying never ends unless they [finish].
List<SearchCommand> mockSampleCommands(
  MockSearchSource source, {
  bool finish = true,
}) => [
  _AnySampleCommand(
    id: const SearchCommandId("sample.open"),
    presentation: const SearchCommandPresentation(
      label: "Open",
      icon: MaterialSymbols.open_in_new_rounded,
    ),
    onExecute: (_) async => const SearchCommandResult.completed(),
  ),
  SearchCommand.single<MockSample>(
    id: const SearchCommandId("sample.move"),
    presentation: SearchCommandPresentation(
      label: "Move to page",
      icon: MaterialSymbols.drive_file_move,
    ),
    matcher: const SearchResultMatcher(mockEntrySearchResultType),
    execute: (context, entry, target) async {
      final page = await context.prompts.show<String>(
        (context) => showPalette(context, _pageQuestion(entry)),
      );
      if (page == null) return const SearchCommandResult.cancelled();
      source.replace(_onPage(target.primary, page));
      return const SearchCommandResult.completed(
        surfaceEffect: SearchSurfaceEffect.refresh(),
      );
    },
  ),
  _AnySampleCommand(
    id: const SearchCommandId("sample.copyName"),
    presentation: SearchCommandPresentation(
      label: "Copy name",
      icon: MaterialSymbols.content_copy_rounded,
    ),
    onExecute: (target) async {
      if (!finish) await Completer<void>().future;
      final name = (target.primary.payload as MockSample).name;
      await Clipboard.setData(ClipboardData(text: name));
      return const SearchCommandResult.completed(
        surfaceEffect: SearchSurfaceEffect.refresh(),
      );
    },
  ),
];

/// A command for a sample of any kind.
class _AnySampleCommand implements SearchCommand {
  const _AnySampleCommand({
    required this.id,
    required this.presentation,
    required this.onExecute,
  });

  @override
  final SearchCommandId id;
  @override
  final SearchCommandPresentation presentation;
  final Future<SearchCommandResult> Function(SearchCommandTarget target)
  onExecute;

  @override
  Iterable<Listenable> get dependencies => const [];

  @override
  SearchCommandState evaluate(SearchCommandTarget target) =>
      const SearchCommandState.enabled();

  @override
  Future<SearchCommandResult> execute(
    SearchCommandExecutionContext context,
    SearchCommandTarget target,
  ) => onExecute(target);
}

/// Asks which page [entry] moves to.
PaletteRequest<String> _pageQuestion(MockSample entry) => PaletteRequest(
  hint: "Move ${entry.name} to",
  rowRenderers: mockSampleRowRenderers,
  contributionBuilder: (_) => SearchContribution(
    session: SearchSession(
      source: MockSearchSource(
        nodes: [
          _section("Pages", [
            for (final MapEntry(key: name, value: page) in _samplePages.entries)
              if (name != entry.facts["page"]) page,
          ]),
        ],
      ),
      interaction: SearchInteraction(
        activation: SearchActivation.custom(
          dependencies: const [],
          evaluate: (_, _) => const SearchActivationState.enabled(),
          activate: (_, result) async => SearchActivationResult.complete(
            (result.payload as MockSample).name,
          ),
        ),
        selectionMode: SearchSelectionMode.single,
      ),
    ),
  ),
);

final mockSampleRowRenderers = <String, SearchResultRowBuilder>{
  for (final type in [
    mockPageSearchResultType,
    mockEntrySearchResultType,
    mockElementDefinitionSearchResultType,
    mockBookSearchResultType,
    mockTagSearchResultType,
  ])
    type.rowRendererId: (row) => SearchResultRow(
      row: row,
      density: SearchResultDensity.row,
      title: row.result.title,
      kindLabel: row.result.subtitle ?? "",
    ),
};

SearchNode _section(String title, Iterable<SearchResult> results) =>
    SearchNode.section(
      id: "sample.$title",
      title: title,
      children: [
        for (final result in results) SearchNode.result(result: result),
      ],
    );

SearchResult _sample(
  SearchResultType type,
  String name,
  String subtitle, [
  Map<String, String?> facts = const {},
]) => SearchResult(
  id: "${type.id}:$name",
  type: type,
  payload: MockSample(name, {
    "kind": type.id,
    "name": name,
    for (final MapEntry(:key, :value) in facts.entries) key: ?value,
  }),
  title: name,
  subtitle: subtitle,
);

final _samplePages = {
  for (final (name, book, chapter) in const [
    ("Arrival", "Story book", "harbour"),
    ("Market", "Story book", "harbour"),
    ("Quest journal", "Story book", "quests"),
    ("Nightfall", "Story book", null),
    ("The lighthouse", "Coastal Tales", null),
  ])
    name: _sample(mockPageSearchResultType, name, "Page in $book", {
      "in": book,
      "chapter": chapter,
    }),
};

final _sampleEntries = [
  for (final (type, name, page, category, tag, speaker) in const [
    (
      "Dialogue",
      "Welcome to the village",
      "Arrival",
      "Dialogue",
      "Main story",
      "Mira",
    ),
    (
      "Dialogue",
      "A missing map",
      "Quest journal",
      "Dialogue",
      "Quest",
      "Jonas",
    ),
    (
      "Dialogue",
      "A light in the fog",
      "The lighthouse",
      "Dialogue",
      "Main story",
      "Mira",
    ),
    (
      "Dialogue choice",
      "Follow the trail",
      "Arrival",
      "Dialogue",
      "Quest",
      "Mira",
    ),
    (
      "Quest objective",
      "Find the bronze key",
      "Market",
      "Quest",
      "Quest",
      null,
    ),
    (
      "Quest reward",
      "The cartographer’s compass",
      "Quest journal",
      "Quest",
      "Quest",
      null,
    ),
    ("Play sound", "Ferry bell", "Nightfall", "World", null, null),
    ("Teleport", "Return to the pier", "Market", "Player", null, null),
    ("Give item", "A weathered map", "Arrival", "Player", null, null),
    (
      "Timed dialogue",
      "Before the last ferry",
      "Nightfall",
      "Dialogue",
      null,
      "Jonas",
    ),
    ("Random dialogue", "Market chatter", "Market", "Dialogue", null, "Mira"),
    (
      "Start quest",
      "A strange arrival",
      "Arrival",
      "Quest",
      "Main story",
      null,
    ),
  ])
    _onPage(
      _sample(mockEntrySearchResultType, name, type, {
        "type": type,
        "category": category,
        "tag": tag,
        "speaker": speaker,
      }),
      page,
    ),
];

/// [entry] with [page] as the page it is on, and the book of that page.
SearchResult _onPage(SearchResult entry, String page) {
  final MockSample(:name, :facts) = entry.payload as MockSample;
  final book = (_samplePages[page]!.payload as MockSample).facts["in"]!;
  return entry.copyWith(
    payload: MockSample(name, {...facts, "page": page, "in": book}),
    subtitle: "${facts["type"]} on $page",
  );
}

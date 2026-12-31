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

/// What a sample result is about: its [name], and the value it has for each
/// filter that applies to it, by the ID of the filter.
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
      values: [
        for (final value in values.sorted()) _filterValue(selectorId, value),
      ],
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

/// The filters of the sample data, which are the ones a Realm has. The values
/// of each depend on the rest of the query.
const mockSampleSelectors = <QuerySelectorDefinition>[
  KeyValueSelectorDefinition(
    id: "book",
    key: "book:",
    name: "Book",
    icon: IconValue.iconify("material-symbols:book"),
    description: "Only show what is in one book",
    multiplicity: QueryMultiplicity.single,
    value: QuerySelectorValue.sourceBacked(),
  ),
  KeyValueSelectorDefinition(
    id: "page",
    key: "page:",
    name: "Page",
    icon: IconValue.iconify("material-symbols:description"),
    description: "Only show what is in one page",
    multiplicity: QueryMultiplicity.single,
    value: QuerySelectorValue.sourceBacked(),
  ),
  authoringTypeSelector,
];

/// The value [name] of the filter [selectorId], as a Realm would tell it.
SearchFilterValue _filterValue(String selectorId, String name) =>
    switch (selectorId) {
      "book" => SearchFilterValue(
        name,
        kind: "Book",
        icon: const IconValue.iconify("material-symbols:book"),
        color: const Color(0xff3f51b5),
      ),
      "page" => SearchFilterValue(
        name,
        kind: "Page",
        detail: "In ${_bookOf(name)}",
        icon: const IconValue.iconify("material-symbols:description"),
        color: const Color(0xff009688),
      ),
      _ => SearchFilterValue(
        name,
        kind: switch (name) {
          "Book" || "Tag" || "Page" => "Type",
          _ => "Entry type",
        },
        icon: const IconValue.iconify("material-symbols:category-outline"),
      ),
    };

MockSearchSource mockMixedGlobalSearchSource({
  MockSearchDisplayState state = MockSearchDisplayState.ready,
  bool hasData = true,
  bool includeGuidance = false,
  Duration searchDelay = Duration.zero,
}) => MockSearchSource(
  state: state,
  sourceSelectors: mockSampleSelectors,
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
              _sample(mockBookSearchResultType, name, "Book", {"book": name}),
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
  Map<String, String> facts = const {},
]) => SearchResult(
  id: "${type.id}:$name",
  type: type,
  payload: MockSample(name, {"type": type.label!, ...facts}),
  title: name,
  subtitle: subtitle,
);

const _bookOfPage = {
  "Arrival": "Story book",
  "Market": "Story book",
  "Quest journal": "Story book",
  "Nightfall": "Story book",
  "The lighthouse": "Coastal Tales",
};

String _bookOf(String page) => _bookOfPage[page]!;

final _samplePages = {
  for (final MapEntry(key: name, value: book) in _bookOfPage.entries)
    name: _sample(mockPageSearchResultType, name, "Page in $book", {
      "book": book,
      "page": name,
    }),
};

final _sampleEntries = [
  for (final (type, name, page) in const [
    ("Dialogue", "Welcome to the village", "Arrival"),
    ("Dialogue", "A missing map", "Quest journal"),
    ("Dialogue", "A light in the fog", "The lighthouse"),
    ("Dialogue choice", "Follow the trail", "Arrival"),
    ("Quest objective", "Find the bronze key", "Market"),
    ("Quest reward", "The cartographer’s compass", "Quest journal"),
    ("Play sound", "Ferry bell", "Nightfall"),
    ("Teleport", "Return to the pier", "Market"),
    ("Give item", "A weathered map", "Arrival"),
    ("Timed dialogue", "Before the last ferry", "Nightfall"),
    ("Random dialogue", "Market chatter", "Market"),
    ("Start quest", "A strange arrival", "Arrival"),
  ])
    _onPage(
      _sample(mockEntrySearchResultType, name, type, {"type": type}),
      page,
    ),
];

/// [entry] with [page] as the page it is on, and the book of that page.
SearchResult _onPage(SearchResult entry, String page) {
  final MockSample(:name, :facts) = entry.payload as MockSample;
  return entry.copyWith(
    payload: MockSample(name, {...facts, "page": page, "book": _bookOf(page)}),
    subtitle: "${facts["type"]} on $page",
  );
}

import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

const _typeSearchResultType = SearchResultType(
  id: "authoring.type",
  rowRendererId: "authoring.type",
  label: "Type",
);

/// How a type search tells about one of its candidates.
@immutable
final class TypeSearchEntry {
  const TypeSearchEntry({
    required this.id,
    required this.label,
    this.display,
    this.words,
    this.chosen = false,
  });

  /// Not empty, and different for each candidate.
  final String id;
  final String label;
  final skir.TypeDisplay? display;

  /// Tells about a type without a [display].
  final TypeInWords? words;

  /// Whether it is what counts now.
  final bool chosen;

  /// What a person reads about it, empty when nobody said anything.
  String get about => words?.about ?? display?.description.trim() ?? "";
}

/// Opens a single choice search over type [candidates].
///
/// [entry] tells about a candidate, which drives matching, sorting and the
/// result rows. Those of [later] are added when they are there. Without them,
/// or when they fail, the search goes on with the others. Completes with the
/// chosen candidate, or null when the search is dismissed.
Future<T?> showTypeSearch<T extends Object>(
  BuildContext context, {
  required String searchHint,
  required Iterable<T> candidates,
  required TypeSearchEntry Function(T candidate) entry,
  Future<Iterable<T>>? later,
  String initialQuery = "",
  ValueChanged<String>? onQueryChanged,
  VoidCallback? onBack,
  Future<void>? cancelled,
}) {
  final values = List<T>.unmodifiable(candidates);
  final identities = <String>{};
  for (final candidate in values) {
    final identity = entry(candidate).id;
    if (identity.isEmpty) {
      throw ArgumentError.value(
        identity,
        "id",
        "Type identity must not be empty",
      );
    }
    if (!identities.add(identity)) {
      throw ArgumentError.value(
        identity,
        "id",
        "Type identities must be unique",
      );
    }
  }
  // It can fail before the search listens to it.
  later?.ignore();
  return showPalette<T>(
    context,
    PaletteRequest(
      contributionBuilder: (_) => SearchContribution(
        session: SearchSession(
          initialQuery: initialQuery,
          source: _TypeSearchSource(
            candidates: values,
            later: later,
            entry: entry,
          ),
          interaction: SearchInteraction(
            activation: SearchActivation.custom(
              dependencies: const [],
              evaluate: (_, _) => const SearchActivationState.enabled(),
              activate: (_, result) async =>
                  SearchActivationResult.complete(result.payload as T),
            ),
            selectionMode: SearchSelectionMode.single,
          ),
        ),
      ),
      hint: searchHint,
      onBack: onBack,
      onQueryChanged: onQueryChanged,
      rowRenderers: {
        _typeSearchResultType.rowRendererId: (row) => _TypeSearchResultItem(
          entry: entry(row.result.payload as T),
          selected: row.selected,
          focused: row.focused,
          onTap: row.onTap,
          shortcutActivator: row.shortcutActivator,
        ),
      },
    ),
    cancelled: cancelled,
  );
}

final class _TypeSearchSource<T extends Object> implements SearchSource {
  _TypeSearchSource({
    required Iterable<T> candidates,
    required this.later,
    required this.entry,
  }) : candidates = List<T>.of(candidates);

  final List<T> candidates;
  final Future<Iterable<T>>? later;
  final TypeSearchEntry Function(T candidate) entry;
  final _snapshots = StreamController<SearchSourceSnapshot>.broadcast(
    sync: true,
  );
  SearchQueryContext? _asked;
  bool _disposed = false;

  @override
  Stream<SearchSourceSnapshot> get snapshots => _snapshots.stream;

  @override
  List<QuerySelectorDefinition> get selectors => const [];

  @override
  void initialize(SearchQueryContext context) {
    search(context);
    unawaited(_addLater());
  }

  Future<void> _addLater() async {
    final Iterable<T> added;
    try {
      added = await later ?? const [];
    } on Object {
      return;
    }
    if (_disposed) return;
    final known = {for (final candidate in candidates) entry(candidate).id};
    candidates.addAll(
      added.where((candidate) => known.add(entry(candidate).id)),
    );
    if (_asked case final context?) search(context);
  }

  @override
  void search(SearchQueryContext context) {
    if (_disposed) return;
    _asked = context;
    final term = context.normalizedQuery.trim().toLowerCase();
    final matches =
        [
              for (final candidate in candidates)
                (candidate: candidate, entry: entry(candidate)),
            ]
            .where((it) {
              if (term.isEmpty) return true;
              return it.entry.label.toLowerCase().contains(term) ||
                  it.entry.about.toLowerCase().contains(term);
            })
            .toList(growable: false)
          ..sort(
            (left, right) => left.entry.label.compareTo(right.entry.label),
          );
    _snapshots.add(
      SearchSourceSnapshot.ready(
        nodes: [
          for (final (:candidate, :entry) in matches)
            SearchNode.result(
              result: SearchResult(
                id: entry.id,
                type: _typeSearchResultType,
                payload: candidate,
                title: entry.label,
                subtitle: entry.about,
              ),
            ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    unawaited(_snapshots.close());
  }
}

final class _TypeSearchResultItem extends StatelessWidget {
  const _TypeSearchResultItem({
    required this.entry,
    required this.selected,
    required this.focused,
    required this.onTap,
    required this.shortcutActivator,
  });

  final TypeSearchEntry entry;
  final bool selected;
  final bool focused;
  final VoidCallback? onTap;
  final ShortcutActivator? shortcutActivator;

  @override
  Widget build(BuildContext context) {
    final color =
        entry.display?.color.toFlutterColor() ??
        Theme.of(context).colorScheme.primary;
    final icon = entry.display?.icon;
    return SearchResultCard(
      color: color,
      density: SearchResultDensity.row,
      prefix: SearchResultIconTile(
        icon: icon?.iconValue == null
            ? Icon(entry.words?.icon ?? Icons.category_outlined)
            : ResourceIcon(icon: icon),
      ),
      selected: selected,
      focused: focused,
      onTap: onTap,
      content: SearchResultSummary(
        name: SearchResultTitle(title: entry.label),
        details: [
          if (entry.about.isNotEmpty)
            SearchResultDescription(description: entry.about),
        ],
      ),
      suffix: entry.chosen || shortcutActivator != null
          ? Row(
              mainAxisSize: MainAxisSize.min,
              spacing: context.spacing.space2,
              children: [
                if (entry.chosen)
                  Icon(
                    Icons.check_rounded,
                    size: 18,
                    color: context.colors.contentPrimary,
                    semanticLabel: "Chosen now",
                  ),
                if (shortcutActivator case final activator?)
                  SearchResultShortcut(activator: activator),
              ],
            )
          : null,
    );
  }
}

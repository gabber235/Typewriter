import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

const _typeSearchResultType = SearchResultType(
  id: "authoring.type",
  rowRendererId: "authoring.type",
  label: "Type",
);

/// Opens a single choice search over type [candidates].
///
/// [id] must give each candidate a unique, non empty identity; [label] and the
/// optional [display] metadata drive matching, sorting and the result rows.
/// [words] tells about one without such metadata. Those of [later] are added when they are there. Without them, or when they
/// fail, the search goes on with the others. [chosen] is marked as the one that
/// counts now. Completes with the chosen
/// candidate, or null when the search is dismissed.
Future<T?> showTypeSearch<T extends Object>(
  BuildContext context, {
  required String searchHint,
  required Iterable<T> candidates,
  required String Function(T candidate) id,
  required String Function(T candidate) label,
  skir.TypeDisplay? Function(T candidate)? display,
  TypeInWords? Function(T candidate)? words,
  Future<Iterable<T>>? later,
  T? chosen,
  String initialQuery = "",
  ValueChanged<String>? onQueryChanged,
  VoidCallback? onBack,
  Future<void>? cancelled,
}) {
  final values = List<T>.unmodifiable(candidates);
  final identities = <String>{};
  for (final candidate in values) {
    final identity = id(candidate);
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
            id: id,
            label: label,
            about: (candidate) =>
                words?.call(candidate)?.about ??
                display?.call(candidate)?.description.trim() ??
                "",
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
        _typeSearchResultType.rowRendererId: (row) {
          final candidate = row.result.payload as T;
          return _TypeSearchResultItem(
            label: label(candidate),
            display: display?.call(candidate),
            words: words?.call(candidate),
            chosen: candidate == chosen,
            selected: row.selected,
            focused: row.focused,
            onTap: row.onTap,
            shortcutActivator: row.shortcutActivator,
          );
        },
      },
    ),
    cancelled: cancelled,
  );
}

final class _TypeSearchSource<T extends Object> implements SearchSource {
  _TypeSearchSource({
    required Iterable<T> candidates,
    required this.later,
    required this.id,
    required this.label,
    required this.about,
  }) : candidates = List<T>.of(candidates);

  final List<T> candidates;
  final Future<Iterable<T>>? later;
  final String Function(T candidate) id;
  final String Function(T candidate) label;

  /// What a person reads about a candidate, empty when nobody said anything.
  final String Function(T candidate) about;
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
    final known = candidates.map(id).toSet();
    candidates.addAll(added.where((candidate) => known.add(id(candidate))));
    if (_asked case final context?) search(context);
  }

  @override
  void search(SearchQueryContext context) {
    if (_disposed) return;
    _asked = context;
    final term = context.normalizedQuery.trim().toLowerCase();
    final matches =
        candidates
            .where((candidate) {
              if (term.isEmpty) return true;
              return label(candidate).toLowerCase().contains(term) ||
                  about(candidate).toLowerCase().contains(term);
            })
            .toList(growable: false)
          ..sort((left, right) => label(left).compareTo(label(right)));
    _snapshots.add(
      SearchSourceSnapshot.ready(
        nodes: [
          for (final candidate in matches)
            SearchNode.result(
              result: SearchResult(
                id: id(candidate),
                type: _typeSearchResultType,
                payload: candidate,
                title: label(candidate),
                subtitle: about(candidate),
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
    required this.label,
    required this.display,
    required this.words,
    required this.chosen,
    required this.selected,
    required this.focused,
    required this.onTap,
    required this.shortcutActivator,
  });

  final String label;
  final skir.TypeDisplay? display;
  final TypeInWords? words;

  /// Whether it is what counts now.
  final bool chosen;
  final bool selected;
  final bool focused;
  final VoidCallback? onTap;
  final ShortcutActivator? shortcutActivator;

  @override
  Widget build(BuildContext context) {
    final color =
        display?.color.toFlutterColor() ??
        Theme.of(context).colorScheme.primary;
    final icon = display?.icon;
    final description = words?.about ?? display?.description.trim();
    return SearchResultCard(
      color: color,
      density: SearchResultDensity.row,
      prefix: SearchResultIconTile(
        icon: icon?.iconValue == null
            ? Icon(words?.icon ?? Icons.category_outlined)
            : ResourceIcon(icon: icon),
      ),
      selected: selected,
      focused: focused,
      onTap: onTap,
      content: SearchResultSummary(
        name: SearchResultTitle(title: label),
        details: [
          if (description != null && description.isNotEmpty)
            SearchResultDescription(description: description),
        ],
      ),
      suffix: chosen || shortcutActivator != null
          ? Row(
              mainAxisSize: MainAxisSize.min,
              spacing: context.spacing.space2,
              children: [
                if (chosen)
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

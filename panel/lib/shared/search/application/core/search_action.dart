import "package:typewriter_panel/typewriter_panel.dart";

/// What a person can do with a result, in the one word the whole search uses
/// for it: on the row, in the footer and in the filter "Action".
///
/// An extension with another kind of action declares its own.
@immutable
final class SearchAction {
  const SearchAction(this.label, {required this.icon, this.description});

  final String label;

  /// An Iconify name.
  final String icon;

  /// What it does with a result, for a person choosing one.
  final String? description;

  /// How a command that does this shows itself.
  SearchCommandPresentation get presentation =>
      SearchCommandPresentation(label: label, icon: icon);

  SearchFilterValue get filterValue => SearchFilterValue(
    label,
    detail: description,
    icon: IconValue.iconify(icon),
  );

  /// The filter that leaves only the results with this action.
  SearchFilter get filter => SearchFilter(searchActionSelector, filterValue);
}

const openAction = SearchAction(
  "Open",
  icon: "material-symbols:open-in-new-rounded",
  description: "What already exists",
);

const createAction = SearchAction(
  "Create",
  icon: "material-symbols:add-rounded",
  description: "Something new",
);

/// Leaves only the results with one [SearchAction]. Its values are the actions
/// of the sources that declare them, see [SearchActions.offering].
const searchActionSelector = KeyValueSelectorDefinition(
  id: "action",
  key: "action:",
  multiplicity: QueryMultiplicity.single,
  value: QuerySelectorValue.sourceBacked(),
  name: "Action",
  icon: IconValue.iconify("material-symbols:bolt-rounded"),
  description: "Only show what you can open, or what you can create",
);

extension SearchActionQuery on SearchQueryContext {
  /// Whether this query leaves results with [action].
  bool allows(SearchAction action) =>
      _allows(selectorExpression, action) ?? true;

  /// Whether this query names [action], so what has it stands alone.
  bool asksFor(SearchAction action) => _names(selectorExpression, action);
}

extension SearchExpressionActions on SearchSelectorExpression {
  /// The filters of this expression other than "Action", or null without any.
  SearchSelectorExpression? get withoutActions {
    switch (this) {
      case SearchSelectorLeafExpression(:final selector):
        return selector.selectorId == searchActionSelector.id ? null : this;
      case SearchSelectorNotExpression(:final expression):
        final inner = expression.withoutActions;
        return inner == null ? null : SearchSelectorExpression.not(inner);
      case SearchSelectorBinaryExpression(
        :final operator,
        :final left,
        :final right,
      ):
        final sides = [?left.withoutActions, ?right.withoutActions];
        return sides.length < 2
            ? sides.firstOrNull
            : SearchSelectorExpression.binary(
                operator: operator,
                left: sides.first,
                right: sides.last,
              );
    }
  }
}

/// Whether [expression] can hold for a result with [action], null while that
/// depends on its other filters.
bool? _allows(SearchSelectorExpression? expression, SearchAction action) {
  switch (expression) {
    case null:
      return null;
    case SearchSelectorLeafExpression(:final selector):
      return selector.selectorId == searchActionSelector.id
          ? _isNamed(selector, action)
          : null;
    case SearchSelectorNotExpression(:final expression):
      return switch (_allows(expression, action)) {
        final allowed? => !allowed,
        null => null,
      };
    case SearchSelectorBinaryExpression(
      :final operator,
      :final left,
      :final right,
    ):
      final sides = [_allows(left, action), _allows(right, action)];
      final settling = operator == SearchSelectorOperator.or;
      if (sides.contains(settling)) return settling;
      return sides.contains(null) ? null : !settling;
  }
}

bool _names(SearchSelectorExpression? expression, SearchAction action) =>
    expression != null &&
    expression.selectors.any(
      (it) => it.selectorId == searchActionSelector.id && _isNamed(it, action),
    );

bool _isNamed(SearchParsedSelector selector, SearchAction action) =>
    selector.value?.toLowerCase() == action.label.toLowerCase();

extension SearchActions on SearchSource {
  /// Declares that every result of this source has [action]. The filter
  /// "Action" then offers it, and a query for another action never reaches
  /// this source. What has results with different actions is several sources.
  SearchSource offering(SearchAction action) =>
      _ActionSearchSource(source: this, action: action);
}

final class _ActionSearchSource extends DelegatingSearchSource {
  _ActionSearchSource({required super.source, required this.action})
    : selectors = List.unmodifiable([
        ...source.selectors,
        searchActionSelector,
      ]);

  final SearchAction action;
  var _initialized = false;

  @override
  final List<QuerySelectorDefinition> selectors;

  @override
  void initialize(SearchQueryContext context) => search(context);

  @override
  void search(SearchQueryContext context) {
    if (!context.allows(action)) {
      cancel();
      emit(SearchSourceSnapshot.ready(nodes: const []));
      return;
    }
    if (_initialized) return super.search(context);
    _initialized = true;
    super.initialize(context);
  }

  @override
  Future<SearchSelectorCompletionResult> completeSelector(
    SearchSelectorCompletionRequest request,
  ) async {
    if (_allows(request.scope, action) == false) {
      return const SearchSelectorCompletionResult(exhaustive: true);
    }
    if (request.selectorId != searchActionSelector.id) {
      return super.completeSelector(request);
    }
    final partial = request.partial.toLowerCase();
    return SearchSelectorCompletionResult(
      values: [
        if (action.label.toLowerCase().contains(partial)) action.filterValue,
      ],
      exhaustive: true,
    );
  }

  @override
  void onSnapshot(SearchSourceSnapshot snapshot) => emit(snapshot);
}

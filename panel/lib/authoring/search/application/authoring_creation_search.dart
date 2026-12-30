import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "authoring_creation_search.freezed.dart";

const authoringCreationSearchResultType = SearchResultType(
  id: "authoring.creation",
  rowRendererId: "authoring.creation",
  label: "Create",
);

const createAuthoringResourceCommandId = SearchCommandId(
  "authoring.resource.create",
);

@freezed
abstract class AuthoringCreationOption with _$AuthoringCreationOption {
  const factory AuthoringCreationOption({
    required skir.TypeDefinitionId type,
    required skir.TypeSelection configuration,
    required String label,

    /// What it is one of, such as a Page.
    @Default("") String kind,
    skir.TypeDisplay? display,
    @Default(SearchQueryContext.empty) SearchQueryContext query,
    String? disabledReason,
  }) = _AuthoringCreationOption;

  const AuthoringCreationOption._();

  String get id => "$configuration";
}

/// Lists catalog creation options without allocating resources. The command
/// resolves destination constraints when invoked, stages through the shared
/// creation owner, and returns navigation as a host effect after admission.
final class AuthoringCreationSearchSource
    implements SearchSource, SearchSelectorCompletionSource {
  /// Reads the selected Realm's catalog once for the query syntax: the scope
  /// keywords its creatable types offer, such as `book:` and `page:`.
  AuthoringCreationSearchSource(this.ref, {this.aim})
    : selectors = List.unmodifiable([
        ...?ref
            .read(selectedWorkingAuthoringDocumentProvider)
            .value
            ?.catalog
            .filterSelectors,
        if (!ref.read(selectedWorkingAuthoringDocumentProvider).hasValue)
          authoringTypeSelector,
      ]);

  /// How many show beside other results.
  static const _mostBesideOthers = 20;

  final Ref ref;

  /// What the search was opened to create.
  final CreationAim? aim;
  final _snapshots = StreamController<SearchSourceSnapshot>.broadcast(
    sync: true,
  );
  SearchQueryContext _query = SearchQueryContext.empty;
  var _disposed = false;
  ProviderSubscription<AsyncValue<AuthoringDocument>>? _working;

  @override
  Stream<SearchSourceSnapshot> get snapshots => _snapshots.stream;

  @override
  final List<QuerySelectorDefinition> selectors;

  @override
  void initialize(SearchQueryContext context) {
    _working = ref.listen(
      selectedWorkingAuthoringDocumentProvider,
      (_, _) => _publish(),
    );
    search(context);
  }

  @override
  void search(SearchQueryContext context) {
    _query = context;
    _publish();
  }

  @override
  Future<SearchSelectorCompletionResult> completeSelector(
    SearchSelectorCompletionRequest request,
  ) async {
    final document = ref.read(selectedWorkingAuthoringDocumentProvider).value;
    if (document == null) return const SearchSelectorCompletionResult();
    return authoringFilterCompletion(
      document.creationFilterValues(
        request.selectorId,
        SearchQueryContext(
          normalizedQuery: "",
          selectors: request.scope?.selectors ?? const [],
        ),
      ),
      request.partial,
    );
  }

  void _publish() {
    if (_disposed) return;
    final document = ref.read(selectedWorkingAuthoringDocumentProvider).value;
    if (document == null) {
      _snapshots.add(SearchSourceSnapshot.loading());
      return;
    }
    final catalog = document.catalog;
    final only = switch (aim) {
      final aim? when aim.also != null && aim.holdsIn(document, _query) => aim,
      _ => null,
    };
    final term = _query.normalizedQuery.trim().toLowerCase();
    final options = <AuthoringCreationOption>[];
    // A new resource goes in one place, which "or" and "not" do not name.
    if (!(_query.selectorExpression?.joinedByAnd ?? true)) {
      _snapshots.add(SearchSourceSnapshot.ready(nodes: const []));
      return;
    }
    for (final type in catalog.creatableTypes) {
      final configuration = catalog.beginSelection(type);
      if (!_query.matchesCreationType(catalog, configuration)) continue;
      if (!_query.matchesCreationScopes(catalog, configuration)) continue;
      for (final choice in catalog.creationChoices(type)) {
        if (term.isNotEmpty && !choice.matches(term)) continue;
        // Nothing a person can do here makes these possible.
        if (!catalog.isFullyChosen(choice.configuration)) continue;
        if (only != null && !only.takes(catalog, choice)) continue;
        final place = document.creationContext(
          choice.configuration,
          _query.selectorValues,
        );
        if (place is CreationUnfit) continue;
        options.add(
          AuthoringCreationOption(
            type: type,
            configuration: choice.configuration,
            label: choice.label,
            kind: catalog.kindName(type),
            display: choice.display,
            query: _query,
            disabledReason: switch (place) {
              CreationScopeUnmatched(:final scopes) => scopes.unmatchedMessage(
                catalog,
              ),
              CreationScoped() || CreationUnfit() => null,
            },
          ),
        );
      }
    }
    // Options about the same argument share a label, and their description
    // starts with what is created.
    options.sort((left, right) {
      final byLabel = left.label.compareTo(right.label);
      if (byLabel != 0) return byLabel;
      return (left.display?.description ?? "").compareTo(
        right.display?.description ?? "",
      );
    });
    _snapshots.add(
      SearchSourceSnapshot.ready(
        nodes: [
          if (options.isNotEmpty)
            SearchNode.section(
              id: "authoring.creation",
              title: "Create",
              children: [
                for (final option in options.take(
                  _query.asksFor(createAction)
                      ? options.length
                      : _mostBesideOthers,
                ))
                  SearchNode.result(
                    result: SearchResult(
                      id: option.id,
                      type: authoringCreationSearchResultType,
                      payload: option,
                      title: option.label,
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _working?.close();
    unawaited(_snapshots.close());
  }
}

SearchCommand createAuthoringResourceCommand({
  required Ref ref,
  required AuthoringScope scope,
  CreationAim? aim,
}) => SearchCommand.single<AuthoringCreationOption>(
  id: createAuthoringResourceCommandId,
  presentation: createAction.presentation,
  matcher: const SearchResultMatcher(authoringCreationSearchResultType),
  evaluate: (option, _) => option.disabledReason == null
      ? const SearchCommandState.enabled()
      : SearchCommandState.disabled(option.disabledReason!),
  execute: (execution, option, target) async {
    final document = ref.read(realmEditingProvider(scope)).document;
    final preferred = ambientCreationResources(ref, scope, document);
    final aimed =
        aim != null &&
            aim.holdsIn(document, option.query) &&
            aim.takes(
              document.catalog,
              document.catalog.creationChoice(option.configuration),
            )
        ? aim
        : null;
    final CreationContext creationContext;
    switch (document.creationContext(
      option.configuration,
      option.query.selectorValues,
      preferredResources: preferred,
    )) {
      case CreationScopeUnmatched(:final scopes):
        return SearchCommandResult.failed(
          message: scopes.unmatchedMessage(document.catalog),
        );
      case CreationUnfit():
        return SearchCommandResult.failed(
          message:
              "${option.label} does not fit there. Choose another place for it.",
        );
      case CreationScoped(:final context):
        // The filter names the place, and two places can have one name.
        creationContext = switch (aimed?.owner) {
          final owner? => ownerCreationContext(
            document,
            owner,
            preferredResources: preferred,
          ),
          null => context,
        };
    }
    final intent = ref.read(resourceCreationProvider(scope)).beginNavigation();
    final created = await execution.prompts.show(
      (context) => ref
          .read(resourceCreationProvider(scope))
          .create(
            context: context,
            request: ResourceCreationRequest(
              type: option.type,
              configuration: option.configuration,
              supplied: aimed?.supplied ?? const [],
            ),
            creationContext: creationContext,
            also: aimed?.also,
          ),
    );
    if (created == null) return const SearchCommandResult.cancelled();
    return SearchCommandResult.completed(
      hostEffects: [
        RevealCreatedAuthoringResourceEffect(resource: created, intent: intent),
      ],
    );
  },
);

extension on List<ScopeUnmatched> {
  /// Names each scope value that matched nothing, such as
  /// `No Book named "Missing"`.
  String unmatchedMessage(CheckedEditorCatalog catalog) => [
    for (final scope in this)
      'No ${catalog.typeSelectionName(catalog.beginSelection(scope.selector.route.ownerRoot))} named "${scope.text}"',
  ].join("; ");
}

import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// What the expressions of one open search see around them.
///
/// A host builds a new context for every change, also for one the search never
/// looks at. The search keeps its place through those and starts over only for
/// a change to something it reads.
final class PortableSearchObservation {
  PortableSearchObservation(this._context);

  PortableInvocationContext _context;
  final _read = <skir.ResourceId>{};

  /// The latest context the search followed.
  PortableInvocationContext get context => _context;

  /// Takes [next] along when it reads the same to this search. Otherwise the
  /// search has to start over, and this keeps the earlier context.
  bool follow(PortableInvocationContext next) {
    if (!_readsAlike(next)) return false;
    _context = next;
    return true;
  }

  bool _readsAlike(PortableInvocationContext next) {
    final before = _context;
    final after = next;
    if (before.catalogGeneration != after.catalogGeneration ||
        before.queries?.catalog != after.queries?.catalog ||
        before.bindings.length != after.bindings.length) {
      return false;
    }
    for (final MapEntry(key: id, value: binding) in before.bindings.entries) {
      final other = after.bindings[id];
      if (other == null ||
          other.value != binding.value ||
          other.location != binding.location ||
          other.schema != binding.schema) {
        return false;
      }
    }
    return _read.every(
      (id) =>
          before.queries?.authored?.resource(id) ==
          after.queries?.authored?.resource(id),
    );
  }

  PortableExpressionResult _record(PortableExpressionResult result) {
    _read.addAll(result.reads.map((read) => read.resource));
    return result;
  }
}

/// Immutable capabilities captured by one portable search composition.
///
/// The HTTP client and history storage are borrowed. The source graph owns
/// every subscription it creates and never disposes these borrowed values.
final class PortableSearchEnvironment {
  const PortableSearchEnvironment({
    required this.catalog,
    required this.budget,
    required this.observation,
    required this.http,
    required this.historyStorage,
    required this.historyNamespace,
    this.watchRealm,
    this.candidateHost,
    this.collectionHost,
    this.reportedHost,
    this.material,
    this.subject,
    this._bindings = const {},
  });

  final CheckedEditorCatalog catalog;
  final skir.EvaluationBudget budget;
  final PortableSearchObservation observation;

  /// Bindings one step of the search adds to the observed ones.
  final Map<skir.ExpressionBindingId, PortableExpressionBinding> _bindings;
  final Client http;
  final SearchHistoryStorage historyStorage;
  final String historyNamespace;
  final Stream<skir.RealmPresentationSearchUpdate> Function(
    skir.RealmPresentationSearchRequest request,
  )?
  watchRealm;
  final PortableCandidateHost? candidateHost;
  final PortableProjectedRowsHost? collectionHost;
  final PortableReportedRowsHost? reportedHost;
  final skir.PresentationMaterial? material;

  /// The subject of [material], whose type arguments close the templates of
  /// the bindings the search declares.
  final skir.TypeSelection? subject;

  PortableInvocationContext get context => _bindings.isEmpty
      ? observation.context
      : observation.context.withBindings(_bindings);

  /// Opens the rows [provider] searches; null when no Realm can be asked.
  PortableProjectedRows? openProjectedRows(
    skir.CollectionSearchProvider provider,
  ) => switch (material) {
    final material? => collectionHost?.openProjectedRows(
      provider.sourceId,
      material: material,
      where: provider.where,
    ),
    null => null,
  };

  /// A copy whose invocation context also binds [bindings].
  PortableSearchEnvironment withBindings(
    Map<skir.ExpressionBindingId, PortableExpressionBinding> bindings,
  ) => PortableSearchEnvironment(
    catalog: catalog,
    budget: budget,
    observation: observation,
    http: http,
    historyStorage: historyStorage,
    historyNamespace: historyNamespace,
    watchRealm: watchRealm,
    candidateHost: candidateHost,
    collectionHost: collectionHost,
    reportedHost: reportedHost,
    material: material,
    subject: subject,
    bindings: {..._bindings, ...bindings},
  );

  /// The type [template] declares in this search's material.
  skir.TypeUse? declaredType(skir.TypeTemplate template) =>
      catalog.declaredBindingType(template, subject);

  /// [value] bound as [declaration] declares it.
  PortableExpressionBinding declared(
    skir.BindingDeclaration declaration,
    skir.DataValue value,
  ) => PortableExpressionBinding(
    value: value,
    schema: switch (declaredType(declaration.type)) {
      final use? => CompletePortablePresentationBinding(use),
      null => null,
    },
  );

  /// The bindings search expressions see: the invocation context, the query,
  /// every selector value and, for row expressions, the
  /// bindings of the [row].
  Map<skir.ExpressionBindingId, PortableExpressionBinding> expressionBindings({
    required SearchQueryContext query,
    required skir.BindingDeclaration queryBinding,
    required Iterable<skir.SearchSelectorDefinition> selectors,
    Iterable<(skir.BindingDeclaration, skir.DataValue)> row = const [],
  }) {
    final bindings = <skir.ExpressionBindingId, PortableExpressionBinding>{
      ...context.bindings,
      queryBinding.id: declared(
        queryBinding,
        skir.DataValue.wrapStringValue(query.normalizedQuery),
      ),
      for (final (declaration, value) in row)
        declaration.id: declared(declaration, value),
    };
    for (final definition in selectors) {
      final values = query.selectors
          .where((value) => value.selectorId == definition.selectorId)
          .map((value) => value.value)
          .whereType<String>()
          .toList(growable: false);
      bindings[definition.valueBinding.id] = declared(
        definition.valueBinding,
        definition.multiplicity == skir.SearchSelectorMultiplicity.multiple
            ? skir.DataValue.createListValue(
                items: [
                  for (final (index, value) in values.indexed)
                    skir.ListItem(
                      id: skir.ItemId(
                        value:
                            "search:${definition.selectorId}:selector:$index",
                      ),
                      value: skir.DataValue.wrapStringValue(value),
                    ),
                ],
              )
            : skir.DataValue.wrapStringValue(values.firstOrNull ?? ""),
      );
    }
    return Map.unmodifiable(bindings);
  }

  /// Evaluates [expression] over [bindings] in this search's material.
  PortableExpressionResult evaluateWith(
    Map<skir.ExpressionBindingId, PortableExpressionBinding> bindings,
    skir.ExpressionNode expression,
  ) => observation._record(
    PortableExpressionEvaluator.located(
      bindings,
      budget: budget,
      catalog: catalog,
      queries: context.queries,
      subject: subject,
    ).evaluate(expression),
  );

  PortableExpressionResult evaluate(
    skir.ExpressionNode expression, {
    required SearchQueryContext query,
    required skir.BindingDeclaration queryBinding,
    required Iterable<skir.SearchSelectorDefinition> selectors,
    Iterable<(skir.BindingDeclaration, skir.DataValue)> row = const [],
  }) => evaluateWith(
    expressionBindings(
      query: query,
      queryBinding: queryBinding,
      selectors: selectors,
      row: row,
    ),
    expression,
  );

  PortableExpressionBinding? binding(skir.ExpressionBindingId id) =>
      context.bindings[id];
}

part of "portable_search_compiler.dart";

/// Watches one search of the Realm, which the panel's transport gives as
/// complete snapshots.
///
/// The Realm sends each value once, and the transport adds them up.
///
/// A failure keeps the rows the same search already found. Losing access
/// clears them, and tells everything around this source to do the same.
final class _PortableRealmSearchSource extends _PortableRemoteSearchSource {
  _PortableRealmSearchSource({
    required this.provider,
    required super.evaluation,
    required super.providerPath,
  }) : super(selectorDefinitions: provider.selectors);

  final skir.RealmCallbackSearchProvider provider;

  @override
  void start(_PortableSearchRequest request) {
    var found = const <SearchNode>[];
    void fail(String message) =>
        finish(request, _searchError(providerPath, message, nodes: found));

    final environment = evaluation.environment;
    final watch = environment.watchRealm;
    if (watch == null) return fail("Realm search is unavailable");
    final definition = environment.catalog.snapshot.capabilities
        .whereType<skir.CapabilityDefinition_searchWrapper>()
        .map((entry) => entry.value)
        .where((entry) => entry.capabilityId == provider.capabilityId)
        .firstOrNull;
    if (definition == null) return fail("The Realm search is not published");
    final payload = evaluation.evaluate(
      provider.payload,
      query: request.context,
      selectors: selectorDefinitions,
    );
    if (payload is! PortableExpressionAvailable) {
      return fail("The Realm search payload is unavailable");
    }
    final subscriptionId = "panel:search:${const Uuid().v4()}";

    void showSnapshot(skir.RealmPresentationSearchSnapshot snapshot) {
      final loading =
          snapshot.status == skir.RealmPresentationSearchStatus.loading;
      if (!loading &&
          snapshot.status != skir.RealmPresentationSearchStatus.ready) {
        return fail(
          snapshot.diagnostics.firstOrNull?.message ?? "Realm search failed",
        );
      }
      found = mapValues(
        snapshot.values,
        provider.key,
        provider.result,
        request.context,
      );
      final guidance = [
        for (final (index, message) in snapshot.guidance.indexed)
          SearchGuidance(id: "$providerPath.guidance.$index", title: message),
      ];
      if (loading) {
        emit(SearchSourceSnapshot.loading(nodes: found, guidance: guidance));
      } else {
        finish(
          request,
          SearchSourceSnapshot.ready(nodes: found, guidance: guidance),
        );
      }
    }

    void showUpdate(skir.RealmPresentationSearchUpdate update) {
      // The transport gives only the updates of this search. An update that
      // names another one is still never shown.
      if (request.isRetired || !update.mayAnswer(subscriptionId)) return;
      switch (update) {
        case skir.RealmPresentationSearchUpdate_snapshotWrapper(:final value):
          showSnapshot(value);
        case skir.RealmPresentationSearchUpdate_unavailableErrorWrapper(
          :final value,
        ):
          fail(
            value.diagnostics.firstOrNull?.message ??
                "Realm search is unavailable",
          );
        case skir.RealmPresentationSearchUpdate_staleObservationErrorWrapper():
          fail("Saved resources changed. Review the operation input");
        case skir.RealmPresentationSearchUpdate_permissionDeniedErrorWrapper(
          :final value,
        ):
          loseAccess(
            request,
            value.diagnostics.firstOrNull?.message ??
                "You may not see what this search finds",
          );
        case skir.RealmPresentationSearchUpdate_internalErrorWrapper():
          fail("Realm search is unavailable");
        case skir.RealmPresentationSearchUpdate_unknown():
          fail("Realm search returned an unknown update");
      }
    }

    void failWith(Object error) {
      final message = "Realm search failed: $error";
      if (isAccessRefusal(error)) return loseAccess(request, message);
      fail(message);
    }

    try {
      final updates =
          watch(
            skir.RealmPresentationSearchRequest(
              subscriptionId: subscriptionId,
              generation: environment.context.catalogGeneration,
              capabilityId: provider.capabilityId,
              payload: payload.value,
              resultType: definition.resultType.portableTemplate,
              query: request.context.realmQuery,
              operationContext: null,
            ),
          ).listen(
            showUpdate,
            onError: failWith,
            onDone: () => fail("Realm search ended before it was complete"),
          );
      // Nobody waits for the release, so a slow or failing one is ignored.
      request.retired.then((_) => updates.cancel()).ignore();
    } on Object catch (error) {
      failWith(error);
    }
  }
}

extension on skir.RealmPresentationSearchUpdate {
  /// Whether this update can answer search [id]. Some failures name no search.
  bool mayAnswer(String id) {
    final subscription = switch (this) {
      skir.RealmPresentationSearchUpdate_snapshotWrapper(:final value) =>
        value.subscriptionId,
      skir.RealmPresentationSearchUpdate_unavailableErrorWrapper(
        :final value,
      ) =>
        value.subscriptionId,
      skir.RealmPresentationSearchUpdate_staleObservationErrorWrapper(
        :final value,
      ) =>
        value.subscriptionId,
      skir.RealmPresentationSearchUpdate_permissionDeniedErrorWrapper(
        :final value,
      ) =>
        value.subscriptionId,
      skir.RealmPresentationSearchUpdate_internalErrorWrapper() ||
      skir.RealmPresentationSearchUpdate_unknown() => null,
    };
    return subscription == null || subscription == id;
  }
}

extension _PortableRealmSearchQuery on SearchQueryContext {
  skir.RealmSearchQuery get realmQuery => skir.RealmSearchQuery(
    normalizedQuery: normalizedQuery,
    selectors: [
      for (final selector in selectors)
        skir.RealmSearchSelector(
          selectorId: selector.selectorId,
          key: selector.key,
          value: selector.value,
        ),
    ],
    selectorExpression: selectorExpression?.realmExpression,
    terms: terms,
  );
}

extension _PortableRealmSelectorExpression on SearchSelectorExpression {
  skir.RealmSearchSelectorExpression get realmExpression => switch (this) {
    SearchSelectorLeafExpression(:final selector) =>
      skir.RealmSearchSelectorExpression.createSelector(
        selectorId: selector.selectorId,
        key: selector.key,
        value: selector.value,
      ),
    SearchSelectorBinaryExpression(
      :final operator,
      :final left,
      :final right,
    ) =>
      skir.RealmSearchSelectorExpression.createBinary(
        operator_: operator == SearchSelectorOperator.and
            ? skir.RealmSearchSelectorOperator.and
            : skir.RealmSearchSelectorOperator.or,
        left: left.realmExpression,
        right: right.realmExpression,
      ),
    SearchSelectorNotExpression(:final expression) =>
      skir.RealmSearchSelectorExpression.createNot(
        expression: expression.realmExpression,
      ),
  };
}

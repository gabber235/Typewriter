import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// Asks the Realm what can be written at [caret] of [source], the text a
/// creator has in the formula at [at], over the unsaved edits of [editing].
///
/// Nothing is offered where no formula can be, or while the saved state keeps
/// changing.
Future<List<skir.FormulaCompletion>> completeRealmFormula({
  required RealmEditing editing,
  required Future<skir.CompleteFormulaResponse> Function(
    skir.CompleteFormulaRequest request,
  )
  complete,
  required skir.ValueLocation at,
  required String source,
  required int caret,
}) async {
  final response = await _askRealm(
    editing,
    (capture) => complete(
      skir.CompleteFormulaRequest(
        generation: capture.document.generation,
        context: capture.context,
        at: at,
        source: source,
        caret: caret,
      ),
    ),
    refused: (response) =>
        response is skir.CompleteFormulaResponse_staleObservationErrorWrapper ||
        response is skir.CompleteFormulaResponse_catalogChangedErrorWrapper,
  );
  return switch (response) {
    null || skir.CompleteFormulaResponse_invalidErrorWrapper() => const [],
    skir.CompleteFormulaResponse_completionsWrapper(:final value) =>
      value.items.toList(),
    _ => throw ApiException.internalServerError(),
  };
}

/// Asks the Realm which types that creators made can be chosen at [at], over
/// the unsaved edits of [editing].
///
/// Nothing is offered while the saved state keeps changing.
Future<List<skir.TypeUse>> offeredRealmTypes({
  required RealmEditing editing,
  required Future<skir.OfferTypesResponse> Function(
    skir.OfferTypesRequest request,
  )
  offer,
  required skir.ValueLocation at,
}) async {
  final response = await _askRealm(
    editing,
    (capture) => offer(
      skir.OfferTypesRequest(
        generation: capture.document.generation,
        context: capture.context,
        at: at,
      ),
    ),
    refused: (response) =>
        response is skir.OfferTypesResponse_staleObservationErrorWrapper ||
        response is skir.OfferTypesResponse_catalogChangedErrorWrapper,
  );
  return switch (response) {
    null || skir.OfferTypesResponse_invalidErrorWrapper() => const [],
    skir.OfferTypesResponse_offeredWrapper(:final value) =>
      value.types.toList(),
    _ => throw ApiException.internalServerError(),
  };
}

/// Asks the Realm what the types mean that the content of [resources] decides,
/// over the unsaved edits of [editing].
///
/// The answer is null while the saved state keeps changing.
Future<ContentTypes?> resolveRealmContentTypes({
  required RealmEditing editing,
  required Future<skir.ResolveContentTypesResponse> Function(
    skir.ResolveContentTypesRequest request,
  )
  resolve,
  required Set<skir.ResourceId> resources,
}) async {
  final response = await _askRealm(
    editing,
    (capture) => resolve(
      skir.ResolveContentTypesRequest(
        generation: capture.document.generation,
        context: capture.context,
        resources: resources.where(capture.document.entries.containsKey),
      ),
    ),
    refused: (response) =>
        response
            is skir.ResolveContentTypesResponse_staleObservationErrorWrapper ||
        response is skir.ResolveContentTypesResponse_catalogChangedErrorWrapper,
  );
  return switch (response) {
    null => null,
    skir.ResolveContentTypesResponse_resolvedWrapper(:final value) =>
      ContentTypes(
        meanings: {for (final type in value.types) type.id: type.meaning},
      ),
    _ => throw ApiException.internalServerError(),
  };
}

/// Asks the Realm for the text of the saved formula at [at] with every name it
/// reads as it is called now, and where those stand, over the unsaved edits of [editing].
///
/// The answer is null where no formula is, or while the saved state keeps
/// changing.
Future<skir.FormulaDisplay?> displayRealmFormula({
  required RealmEditing editing,
  required Future<skir.DisplayFormulaResponse> Function(
    skir.DisplayFormulaRequest request,
  )
  display,
  required skir.ValueLocation at,
}) async {
  final response = await _askRealm(
    editing,
    (capture) => display(
      skir.DisplayFormulaRequest(
        generation: capture.document.generation,
        context: capture.context,
        at: at,
      ),
    ),
    refused: (response) =>
        response is skir.DisplayFormulaResponse_staleObservationErrorWrapper ||
        response is skir.DisplayFormulaResponse_catalogChangedErrorWrapper,
  );
  return switch (response) {
    null || skir.DisplayFormulaResponse_invalidErrorWrapper() => null,
    skir.DisplayFormulaResponse_displayWrapper(:final value) => value,
    _ => throw ApiException.internalServerError(),
  };
}

/// Asks the Realm what is wrong with [source], the text a creator has in the
/// formula at [at], and what its parts are, over the unsaved edits of
/// [editing].
///
/// The answer is empty where no formula can be, or while the saved state keeps
/// changing.
Future<skir.FormulaExplanation> explainRealmFormula({
  required RealmEditing editing,
  required Future<skir.ExplainFormulaResponse> Function(
    skir.ExplainFormulaRequest request,
  )
  explain,
  required skir.ValueLocation at,
  required String source,
}) async {
  final response = await _askRealm(
    editing,
    (capture) => explain(
      skir.ExplainFormulaRequest(
        generation: capture.document.generation,
        context: capture.context,
        at: at,
        source: source,
      ),
    ),
    refused: (response) =>
        response is skir.ExplainFormulaResponse_staleObservationErrorWrapper ||
        response is skir.ExplainFormulaResponse_catalogChangedErrorWrapper,
  );
  return switch (response) {
    null || skir.ExplainFormulaResponse_invalidErrorWrapper() =>
      skir.FormulaExplanation.defaultInstance,
    skir.ExplainFormulaResponse_explanationWrapper(:final value) => value,
    _ => throw ApiException.internalServerError(),
  };
}

/// Asks the Realm for the inputs that would let the formula at [at] have its
/// values for certain once it reads [source], over the unsaved edits of
/// [editing].
///
/// The answer is empty where nothing can be fixed, or while the saved state
/// keeps changing.
Future<List<skir.FormulaInputFix>> prepareRealmInputFixes({
  required RealmEditing editing,
  required Future<skir.PrepareInputFixesResponse> Function(
    skir.PrepareInputFixesRequest request,
  )
  prepare,
  required skir.ValueLocation at,
  required String source,
}) async {
  final response = await _askRealm(
    editing,
    (capture) => prepare(
      skir.PrepareInputFixesRequest(
        generation: capture.document.generation,
        context: capture.context,
        at: at,
        source: source,
      ),
    ),
    refused: (response) =>
        response
            is skir.PrepareInputFixesResponse_staleObservationErrorWrapper ||
        response is skir.PrepareInputFixesResponse_catalogChangedErrorWrapper,
  );
  return switch (response) {
    null || skir.PrepareInputFixesResponse_invalidErrorWrapper() => const [],
    skir.PrepareInputFixesResponse_fixesWrapper(:final value) =>
      value.items.toList(),
    _ => throw ApiException.internalServerError(),
  };
}

/// What [ask] answers about the current draft of [editing], or null when it is
/// still [refused] after a refresh: a second refusal means the saved state
/// keeps changing.
Future<T?> _askRealm<T>(
  RealmEditing editing,
  Future<T> Function(OperationWorkspaceCapture capture) ask, {
  required bool Function(T response) refused,
}) async {
  for (var refusals = 0; refusals < 2; refusals++) {
    final response = await ask(editing.captureOperationContext());
    if (!refused(response)) return response;
    await editing.refreshConfirmed();
  }
  return null;
}

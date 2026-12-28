part of "authored_presentation_host.dart";

/// What the formulas of this resource can read, and how they read now.
extension _AuthoredPresentationFormulas on AuthoredPresentationHost {
  FormulaCompleter? _formulaCompleter(skir.ValueLocation at) =>
      switch ((edit, formulas.complete)) {
        (final binding?, final complete?) =>
          (source, caret) => completeRealmFormula(
            editing: binding.workspace,
            complete: complete,
            at: at,
            source: source,
            caret: caret,
          ),
        _ => null,
      };

  FormulaExplainer? _formulaExplainer(skir.ValueLocation at) =>
      switch ((edit, formulas.explain)) {
        (final binding?, final explain?) => (source) => explainRealmFormula(
          editing: binding.workspace,
          explain: explain,
          at: at,
          source: source,
        ),
        _ => null,
      };

  SavedFormula? _savedFormula(skir.ValueLocation at) {
    final editing = edit?.workspace;
    final display = formulas.display;
    final confirmed = editing?.state.confirmed;
    if (editing == null || display == null || confirmed == null) return null;
    final formula = _storedAt(confirmed, at);
    final source = formula?.authoredField("source")?.authoredString;
    final reads = formula?.authoredField("references")?.authoredItems;
    if (source == null || reads == null || reads.isEmpty) return null;
    // The author of unsaved text wrote the names they see.
    if (_storedAt(editing.document, at) != formula) return null;
    return SavedFormula(
      at: at,
      source: source,
      observation: confirmed.confirmedObservation,
      display: () =>
          displayRealmFormula(editing: editing, display: display, at: at),
    );
  }

  skir.DataValue? _storedAt(
    AuthoringDocument document,
    skir.ValueLocation at,
  ) => switch (document.resource(at.resource)?.readAt(at.path)) {
    PortablePathValue(:final value) => value,
    _ => null,
  };
}

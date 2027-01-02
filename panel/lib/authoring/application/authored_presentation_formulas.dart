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

  CreatorTypes _creatorTypes(skir.ValueLocation at) => CreatorTypes(
    nameOf: authored.nameOf,
    offered: switch ((edit, offerTypes)) {
      (final binding?, final offer?) => () => offeredRealmTypes(
        editing: binding.workspace,
        offer: offer,
        at: at,
      ),
      _ => null,
    },
  );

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

  FormulaFixer? _formulaFixer(skir.ValueLocation at) =>
      switch ((edit, formulas.prepareFixes)) {
        (final binding?, final prepare?) => (source) async {
          final fixes = await prepareRealmInputFixes(
            editing: binding.workspace,
            prepare: prepare,
            at: at,
            source: source,
          );
          return [
            for (final fix in fixes)
              FormulaFix(
                label: "Ask for ${fix.name}",
                detail: binding.document._told(fix, source),
                apply: () => binding.stagePrepared(
                  label: "Ask for ${fix.name}",
                  edit: fix.edit,
                ) is! EditStageRejected,
              ),
          ];
        },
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
      changes: editing,
      observation: () => editing.state.confirmed?.confirmedObservation,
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

extension on AuthoringDocument {
  /// What [fix] changes for a formula that reads [source], and what is left for
  /// its creator.
  String _told(skir.FormulaInputFix fix, String source) {
    String named(Iterable<skir.ResourceId> resources) =>
        {for (final id in resources) nameOf(id)}.join(", ");
    final waiting = fix.waiting.map((link) => link.resource);
    return [
      if (fix.asked.isEmpty)
        "Reads the input ${fix.name}, which is there already."
      else
        "Adds the input ${fix.name} to ${named(fix.asked)}.",
      if (fix.text != source) "The formula then reads ${fix.text}.",
      if (waiting.isNotEmpty)
        "Still to fill in on the ${waiting.length == 1 ? "link" : "links"} "
            "from ${named(waiting)}.",
    ].join(" ");
  }
}

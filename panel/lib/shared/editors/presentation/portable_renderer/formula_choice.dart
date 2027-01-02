part of "../portable_presentation_renderer.dart";

/// Offers the few values a variable mostly has next to giving it a formula.
/// What a person chooses stays in sight, so a field that is nearly always the
/// same takes one line.
class _FormulaChoice extends HookWidget {
  const _FormulaChoice({
    required this.scope,
    required this.control,
    required this.choice,
    required this.position,
    required this.formula,
  });

  final PortablePresentationScope scope;
  final skir.BoundControl control;
  final skir.FormulaChoice choice;
  final PortablePosition position;

  /// Edits the formula that is there now.
  final Widget Function() formula;

  static const _formula = "formula";

  @override
  Widget build(BuildContext context) {
    final target = scope.diagnosticTarget(control.binding);
    final left = useMemoized(_LeftValues.new, [target]);
    final around = useFocusNode(
      debugLabel: "Formula choice",
      canRequestFocus: false,
      skipTraversal: true,
    );
    final catalog = scope.catalog;
    final given = {
      for (final plain in choice.values)
        plain.choiceId: switch (plain.value) {
          final value? => switch (scope.evaluate(value)) {
            PortableExpressionAvailable(:final value) => value.authoredPayload,
            _ => null,
          },
          null => null,
        },
    };
    final held = position.value?.authoredField("value")?.authoredPayload;
    final selected = position.holdsFormula
        ? _formula
        : choice.values
              .where(
                (plain) => plain.value != null && given[plain.choiceId] == held,
              )
              .followedBy(choice.values.where((plain) => plain.value == null))
              .firstOrNull
              ?.choiceId;
    final choices = [
      for (final plain in choice.values)
        Choice(
          value: plain.choiceId,
          label: _actionText(scope, plain.label) ?? plain.choiceId,
        ),
      Choice(
        value: _formula,
        label: _actionText(scope, choice.formulaLabel) ?? "Formula",
      ),
    ];

    void choose(String chosen) {
      if (chosen == selected || catalog == null) return;
      if (chosen == _formula) {
        scope.write(control.binding, left.formulaAgain(position));
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!context.mounted) return;
          around.descendants
              .firstWhereOrNull(_FormulaSwitch._isInput)
              ?.requestFocus();
        });
        return;
      }
      left.keep(position);
      final empty = catalog.plainValue(position.schema);
      final value = given[chosen];
      scope.write(
        control.binding,
        value == null
            ? empty
            : empty.withAuthoredPayload(
                skir.DataValue.createRecord(
                  fields: [skir.FieldValue(name: "value", value: value)],
                ),
              ),
      );
    }

    final name = scope.associationFor(control).semanticLabel;
    return Focus(
      focusNode: around,
      canRequestFocus: false,
      skipTraversal: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          _tellingAssociation(
            control,
            scope,
            (findings) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                ChoiceControl<String>(
                  choices: choices,
                  selected: selected,
                  enabled: scope.canExecuteAction,
                  initialization: SelectionInitializationPolicy.explicit,
                  semanticLabel: name,
                  onSelected: choose,
                ),
                // The formula below says itself what is wrong with it.
                PortableDiagnosticMessages(
                  diagnostics: position.holdsFormula ? const [] : findings,
                ),
              ],
            ),
            beside: (context) => ChoiceBar.widthFor(context, choices),
          ),
          ChangingSize(
            duration: const Duration(milliseconds: 240),
            alignment: AlignmentDirectional.topStart,
            child: position.holdsFormula
                ? Padding(
                    padding: EdgeInsets.only(top: context.spacing.space2),
                    child: formula(),
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }
}

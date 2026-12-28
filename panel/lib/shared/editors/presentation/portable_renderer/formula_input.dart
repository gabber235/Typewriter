part of "../portable_presentation_renderer.dart";

extension _PortableFormulaInputRendering on PortablePresentationNodeRenderer {
  /// The editor of this control, with a switch between a value and a formula
  /// where its position takes one. A formula replaces the whole editor, so
  /// nothing below it can be edited. A function is always a formula, so it has
  /// no switch.
  _CollectionEditorContinuation formulaContinuation(
    PreparedNode prepared, {
    required AuthoredBindingAddress owner,
    required AuthoredBindingAddress? sourceOwner,
  }) {
    final PreparedNode(:scope, :available) = prepared;
    final control = node.boundControl;
    final position = control == null || scope.read(control.binding) == null
        ? null
        : scope.position(control.binding);
    if (control != null &&
        position != null &&
        position.schema.holdsFunctionBody &&
        node.element is skir.PresentationElement_defaultPresentationWrapper) {
      return _CollectionEditorContinuation(
        owner: owner,
        scope: scope,
        layout: CollectionEntryLayout.inline,
        render: (context, _) => _renderNode(
          context,
          node.element!,
          scope,
          available,
          renderedContent: _functionBodyEditor(control, scope, position),
        ),
      );
    }
    if (control == null || position?.formulaCase == null) {
      return collectionContinuation(
        scope,
        available,
        owner: owner,
        sourceOwner: sourceOwner,
      );
    }
    final association = _formulaAssociation(control, scope);
    Widget switching(Widget editor) => _FormulaSwitch(
      scope: scope,
      reference: control.binding,
      position: position!,
      label: association.semanticLabel ?? association.label,
      child: editor,
    );
    if (position!.holdsFormula) {
      return _CollectionEditorContinuation(
        owner: owner,
        scope: scope,
        layout: CollectionEntryLayout.inline,
        render: (context, _) => switching(
          _renderNode(
            context,
            node.element!,
            scope,
            available,
            renderedContent: _formulaEditor(
              control,
              scope,
              association,
              formula: control.binding._field("formula"),
              source: control.binding._field("formula")._field("source"),
            ),
          ),
        ),
      );
    }
    final plain = collectionContinuation(
      scope,
      available,
      owner: owner,
      sourceOwner: sourceOwner,
    );
    return plain.copyWith(
      render: (context, headerBuilder) =>
          switching(plain.render(context, headerBuilder)),
    );
  }

  /// The label the plain editor of [control] would show, so switching to a
  /// formula keeps the name of the field.
  ResolvedFieldAssociation _formulaAssociation(
    skir.BoundControl control,
    PortablePresentationScope scope,
  ) {
    final selected = switch (node.element) {
      skir.PresentationElement_defaultPresentationWrapper(:final value) =>
        selectDefault(value, scope),
      _ => null,
    };
    final association = selected is ReadyEditorSelection
        ? selected.fieldAssociation
        : null;
    return (association ?? scope.associationFor(control)).withFallbackLabel(
      scope.recordOwning(control.binding)?.field,
    );
  }

  /// Edits the function body at [control]. A nullable one can be cleared.
  Widget _functionBodyEditor(
    skir.BoundControl control,
    PortablePresentationScope scope,
    PortablePosition position,
  ) {
    final association = _formulaAssociation(control, scope);
    final editor = _formulaEditor(
      control,
      scope.withFunctionBody(control.binding),
      association,
      formula: control.binding,
      source: skir.BindingRef(
        bindingId: _functionSourceBinding,
        path: editorRootPath,
      ),
    );
    if (position.schema is! skir.TypeUse_nullableWrapper ||
        position.value == skir.DataValue.null_ ||
        !scope.canExecuteAction) {
      return editor;
    }
    final label = association.label;
    return Builder(
      builder: (context) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: context.spacing.space2,
        children: [
          Expanded(child: editor),
          IconButton(
            tooltip: label == null ? "Clear value" : "Clear $label",
            icon: const Icon(Icons.clear),
            onPressed: () => scope.write(control.binding, skir.DataValue.null_),
          ),
        ],
      ),
    );
  }

  /// Edits the text at [source], that of [formula] at [control]. The frame
  /// around it stands for the whole position, so a finding on the formula
  /// shows here.
  Widget _formulaEditor(
    skir.BoundControl control,
    PortablePresentationScope outer,
    ResolvedFieldAssociation association, {
    required skir.BindingRef formula,
    required skir.BindingRef source,
  }) {
    final scope = outer.copyWith(
      associatedControl: control,
      fieldAssociation: association,
    );
    skir.ExpressionNode text(String value) =>
        skir.ExpressionNode.wrapLiteral(skir.DataValue.wrapStringValue(value));
    final name = association.semanticLabel ?? association.label;
    return _controlAssociation(
      control,
      scope,
      FormulaCompletionScope(
        complete: _formulaCompleter(scope, source),
        explain: _formulaExplainer(scope, source),
        fix: _formulaFixer(scope, source),
        child: FormulaDisplayScope(
          formula: _savedFormula(scope, source),
          child: Builder(
            builder: (context) => PortablePresentationNodeRenderer(
              node: skir.PresentationNode(
                nodeId: "${node.nodeId}.formula",
                properties: skir.PresentationProperties.defaultInstance,
                element: skir.PresentationElement.createTextInput(
                  control: skir.BoundControl(
                    binding: source,
                    label: text("Formula"),
                    description: null,
                    prefix: null,
                    semanticLabel: name == null ? null : text("$name formula"),
                  ),
                  appearance: null,
                  content: null,
                  mappings: null,
                  entry: null,
                  options: skir.TextEditingOptions.defaultInstance,
                ),
                header: null,
              ),
              scope: scope._restatingFormula(
                formula,
                source: source,
                display: FormulaDisplayScope.displayOf(context),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// What completes the formula whose text is at [source], or null where this
  /// presentation cannot ask.
  FormulaCompleter? _formulaCompleter(
    PortablePresentationScope scope,
    skir.BindingRef source,
  ) => switch ((scope.host, _formulaAt(scope, source))) {
    (final PortableFormulaCompletionHost host, final formula?)
        when scope.canExecuteAction =>
      host.formulaCompleter(formula),
    _ => null,
  };

  /// What says what the formula whose text is at [source] means, or null where
  /// this presentation cannot ask.
  FormulaExplainer? _formulaExplainer(
    PortablePresentationScope scope,
    skir.BindingRef source,
  ) => switch ((scope.host, _formulaAt(scope, source))) {
    (final PortableFormulaExplanationHost host, final formula?) =>
      host.formulaExplainer(formula),
    _ => null,
  };

  /// What fixes the formula whose text is at [source], or null where this
  /// presentation cannot change it.
  FormulaFixer? _formulaFixer(
    PortablePresentationScope scope,
    skir.BindingRef source,
  ) => switch ((scope.host, _formulaAt(scope, source))) {
    (final PortableFormulaFixHost host, final formula?)
        when scope.canExecuteAction =>
      host.formulaFixer(formula),
    _ => null,
  };

  /// The saved formula whose text is at [source], where it can read otherwise
  /// than it is stored.
  SavedFormula? _savedFormula(
    PortablePresentationScope scope,
    skir.BindingRef source,
  ) => switch ((scope.host, _formulaAt(scope, source))) {
    (final PortableFormulaDisplayHost host, final formula?) =>
      host.savedFormula(formula),
    _ => null,
  };

  /// Where the formula is whose text is at [source].
  skir.ValueLocation? _formulaAt(
    PortablePresentationScope scope,
    skir.BindingRef source,
  ) {
    final text = scope.location(source);
    if (text == null) return null;
    return skir.ValueLocation(
      resource: text.resource,
      path: skir.ValuePath(segments: text.path.segments.toList()..removeLast()),
    );
  }
}

final _functionSourceBinding = skir.ExpressionBindingId(
  value: "function_source",
);

extension on skir.BindingRef {
  skir.BindingRef _field(String name) => skir.BindingRef(
    bindingId: bindingId,
    path: skir.ValuePath(
      segments: [
        ...path.segments,
        skir.PathSegment.createField(name: name),
      ],
    ),
  );
}

extension _FunctionBodyScope on PortablePresentationScope {
  /// This scope where writing the text at [source] also says which names of
  /// [formula], read as [display], its creator left alone. Text that says so by
  /// itself is written as it always is.
  PortablePresentationScope _restatingFormula(
    skir.BindingRef formula, {
    required skir.BindingRef source,
    required skir.FormulaDisplay? display,
  }) => copyWith(
    projectedWriters: {
      ...projectedWriters,
      source.bindingId:
          (reference, value, {reads = const <skir.ValueLocation>[]}) {
            final text = reference == source ? value.authoredString : null;
            final current = text == null ? null : read(formula);
            final restated = text == null || current == null
                ? null
                : restatedFormula(current, text, display: display);
            return restated == null
                ? apply(reference, value, reads: reads)
                : apply(formula, restated, reads: reads);
          },
    },
  );

  /// This scope with the text of the function body at [reference] bound to
  /// [_functionSourceBinding]. Writing it writes the whole body, so a function
  /// that has none yet gets one.
  PortablePresentationScope withFunctionBody(skir.BindingRef reference) {
    final position = location(reference);
    final source = skir.PathSegment.createField(name: "source");
    final binding = PortableExpressionBinding(
      value:
          read(reference)?.authoredField("source") ?? skir.DataValue.unfilled,
      location: position == null
          ? null
          : skir.ValueLocation(
              resource: position.resource,
              path: skir.ValuePath(
                segments: [...position.path.segments, source],
              ),
            ),
      schema: CompletePortablePresentationBinding(
        skir.TypeUse.wrapScalar(skir.ScalarKind.text),
      ),
    );
    return copyWith(
      bindings: {...bindings, _functionSourceBinding: binding},
      projectedWriters: {
        ...projectedWriters,
        _functionSourceBinding: (
          _,
          value, {
          reads = const <skir.ValueLocation>[],
        }) => apply(reference, formulaOf(value), reads: reads),
      },
      authoredAliases: {
        ...authoredAliases,
        _functionSourceBinding:
            authoredAliases.resolve(reference)?.append([source]) ??
            AuthoredBindingAddress.binding(_functionSourceBinding, binding),
      },
    );
  }
}

/// [child], the editor of [position], beside the button that replaces its
/// whole value with a formula or its formula with a value.
///
/// A control can delegate to another one over the same value; only the
/// outermost shows the button.
class _FormulaSwitch extends StatelessWidget {
  const _FormulaSwitch({
    required this.scope,
    required this.reference,
    required this.position,
    required this.label,
    required this.child,
  });

  final PortablePresentationScope scope;
  final skir.BindingRef reference;
  final PortablePosition position;
  final String? label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final target = scope.diagnosticTarget(reference);
    if (_FormulaSwitchTarget.maybeOf(context) == target) return child;
    final formula = position.holdsFormula;
    final use = formula ? "Use a value" : "Use a formula";
    final catalog = scope.catalog;
    return _FormulaSwitchTarget(
      target: target,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: context.spacing.space2,
        children: [
          Expanded(child: child),
          if (scope.canExecuteAction && catalog != null)
            IconButton(
              tooltip: label == null ? use : "$use for $label",
              isSelected: formula,
              icon: const Icon(Icons.functions),
              onPressed: () => scope.write(
                reference,
                formula
                    ? catalog.plainValue(position.schema)
                    : position.unfinishedFormula!,
              ),
            ),
        ],
      ),
    );
  }
}

/// The value whose formula switch is already shown around this subtree.
class _FormulaSwitchTarget extends InheritedWidget {
  const _FormulaSwitchTarget({required this.target, required super.child});

  final PortableDiagnosticTarget target;

  static PortableDiagnosticTarget? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<_FormulaSwitchTarget>()
      ?.target;

  @override
  bool updateShouldNotify(_FormulaSwitchTarget oldWidget) =>
      oldWidget.target != target;
}

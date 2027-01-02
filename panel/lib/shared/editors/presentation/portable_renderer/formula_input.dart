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
    if (control != null) {
      final undecided = undecidedContinuation(prepared, control, owner: owner);
      if (undecided != null) return undecided;
    }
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
    if (control == null ||
        position?.formulaCase == null ||
        !position!.holdsFormula && _givesWayToOnlyField(control, scope)) {
      return collectionContinuation(
        scope,
        available,
        owner: owner,
        sourceOwner: sourceOwner,
      );
    }
    final association = _formulaAssociation(control, scope);
    if (control.formulaChoice case final choice?) {
      final named = scope.copyWith(
        associatedControl: control,
        fieldAssociation: association,
      );
      return _CollectionEditorContinuation(
        owner: owner,
        scope: scope,
        layout: CollectionEntryLayout.inline,
        render: (context, _) => _renderNode(
          context,
          node.element!,
          scope,
          available,
          renderedContent: _FormulaChoice(
            scope: named,
            control: control,
            choice: choice,
            position: position,
            formula: () => _formulaEditor(
              control,
              scope,
              ResolvedFieldAssociation(
                semanticLabel: association.semanticLabel ?? association.label,
              ),
              formula: control.binding._field("formula"),
              source: control.binding._field("formula")._field("source"),
            ),
          ),
        ),
      );
    }
    Widget switching(Widget editor) => _FormulaSwitch(
      scope: scope,
      reference: control.binding,
      position: position,
      label: association.semanticLabel ?? association.label,
      child: editor,
    );
    if (position.holdsFormula) {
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

  /// Whether the value at [control] shows as the one field it holds, which can
  /// be a formula itself. Two switches beside one field would not say which
  /// does what.
  bool _givesWayToOnlyField(
    skir.BoundControl control,
    PortablePresentationScope scope,
  ) {
    final nested = scope.withConfiguredValue(control.binding);
    if (nested == null) return false;
    final only = _onlyField(_selectionFor(control.binding, scope), nested);
    return only != null &&
        scope.position(control.binding._field(only))?.formulaCase != null;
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
    return LabelEnd(
      label: label,
      end: Button.icon(
        label: label == null ? "Clear value" : "Clear $label",
        size: ButtonSize.small,
        icon: const Icon(Icons.clear),
        onPressed: () => scope.write(control.binding, skir.DataValue.null_),
      ),
      child: editor,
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
    final input = skir.BoundControl(
      formulaChoice: null,
      binding: source,
      label: null,
      description: null,
      prefix: null,
      semanticLabel: name == null ? null : text("$name formula"),
    );
    return _tellingAssociation(
      control,
      scope,
      (findings) => FormulaDisplayScope(
        formula: _savedFormula(scope, source),
        child: Builder(
          builder: (context) => _formulaInput(
            context,
            input,
            scope._restatingFormula(
              formula,
              source: source,
              display: FormulaDisplayScope.displayOf(context),
            ),
            name: name,
            wanted: _wantedType(control, outer),
            findings: [for (final finding in findings) finding.message],
          ),
        ),
      ),
    );
  }

  Widget _formulaInput(
    BuildContext context,
    skir.BoundControl input,
    PortablePresentationScope scope, {
    required String? name,
    required skir.TypeUse? wanted,
    required List<String> findings,
  }) {
    final source = input.binding;
    final current = scope.read(source)?.authoredPayload;
    return _controlFrame(
      input,
      scope,
      _PortableEntryEditing(
        key: _entryKey(scope, source),
        scope: scope,
        control: input,
        mappings: null,
        parse: skir.DataValue.wrapStringValue,
        builder: (context, write, _, _) => _PortableControlInteraction(
          scope: scope,
          builder: (context, states, _) => FormulaField(
            semanticLabel: switch (name ??
                _PortableHeaderTitle.maybeOf(context)) {
              final name? => "$name formula",
              null => "Formula",
            },
            source:
                FormulaDisplayScope.maybeOf(context) ??
                current?.authoredString ??
                "",
            title: name ?? "Formula",
            help: FormulaHelp(
              complete: _formulaCompleter(scope, source),
              explain: _formulaExplainer(scope, source),
              watch: _formulaWatcher(scope, source),
              fix: _formulaFixer(scope, source),
            ),
            wanted: switch (scope.catalog) {
              final catalog? when wanted != null => formulaTypeName(
                wanted,
                catalog,
              ),
              _ => null,
            },
            grammar: switch (wanted) {
              skir.TypeUse_namedWrapper(:final value)
                  when value.definition == skir.changesDefinition =>
                FormulaGrammar.changes,
              skir.TypeUse_scalarWrapper(value: skir.ScalarKind.type) =>
                FormulaGrammar.type,
              _ => FormulaGrammar.expression,
            },
            findings: findings,
            states: states,
            enabled: scope.enabled,
            look: _controlStyle(context, scope, null).look,
            onChanged: scope.readOnly
                ? null
                : (text) => write(skir.DataValue.wrapStringValue(text)),
          ),
        ),
      ),
      labelsInput: true,
    );
  }

  /// The type a formula at [control] must give, or null when any will do.
  skir.TypeUse? _wantedType(
    skir.BoundControl control,
    PortablePresentationScope scope,
  ) => scope.position(control.binding)?.formulaCase?.arguments.firstOrNull;

  /// What says what parts of the formula whose text is at [source] give right
  /// now, or null where this presentation cannot ask.
  FormulaWatcher? _formulaWatcher(
    PortablePresentationScope scope,
    skir.BindingRef source,
  ) => switch ((scope.host, _formulaAt(scope, source))) {
    (final PortableFormulaValuesHost host, final formula?) => scope.answer((
      #formulaWatcher,
      formula,
    ), () => host.formulaWatcher(formula)),
    _ => null,
  };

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
    (final PortableFormulaDisplayHost host, final formula?) => scope.answer((
      #savedFormula,
      formula,
    ), () => host.savedFormula(formula)),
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
  skir.BindingRef _field(String name) =>
      skir.BindingRef(bindingId: bindingId, path: path.field(name));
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
/// Nothing is lost by a look at the other side. A plain value becomes the
/// formula that gives just that value, and a formula or value that was here
/// before comes back.
///
/// A control can delegate to another one over the same value; only the
/// outermost shows the button.
class _FormulaSwitch extends HookWidget {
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
    final left = useMemoized(_LeftValues.new, [target]);
    final around = useFocusNode(
      debugLabel: "Formula switch",
      canRequestFocus: false,
      skipTraversal: true,
    );
    if (_FormulaSwitchTarget.maybeOf(context) == target) return child;
    final formula = position.holdsFormula;
    final use = formula ? "Use a value" : "Use a formula";
    final catalog = scope.catalog;
    final mayWrite = scope.canExecuteAction && catalog != null;

    void change() {
      final next = formula
          ? left.valueInstead(position, catalog!)
          : left.formulaInstead(position);
      final wasInside = around.hasFocus;
      final typed = _isInput(FocusManager.instance.primaryFocus);
      scope.write(reference, next);
      if (!wasInside) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted || around.hasFocus) return;
        final inputs = typed ? around.descendants.where(_isInput) : null;
        (inputs?.firstOrNull ?? around.traversalDescendants.firstOrNull)
            ?.requestFocus();
      });
    }

    final inside = Focus(
      focusNode: around,
      canRequestFocus: false,
      skipTraversal: true,
      child: child,
    );
    return _FormulaSwitchTarget(
      target: target,
      child: RegisteredActionShortcuts(
        shortcuts: [
          if (mayWrite)
            ActionShortcut(
              command: FieldCommands.switchFormula,
              label: use,
              priority: 80,
              onInvoke: (_) => change(),
            ),
        ],
        child: mayWrite
            ? LabelEnd(
                label: label,
                end: Button.icon(
                  label: label == null ? use : "$use for $label",
                  command: FieldCommands.switchFormula,
                  size: ButtonSize.small,
                  selected: formula,
                  // Nearly every field has one, so it stays quiet until used.
                  icon: Icon(
                    Icons.functions,
                    color: formula ? null : context.colors.contentSecondary,
                  ),
                  onPressed: change,
                ),
                child: inside,
              )
            : inside,
      ),
    );
  }

  static bool _isInput(FocusNode? node) =>
      node?.context?.findAncestorWidgetOfExactType<EditableText>() != null;
}

/// What one position held on the side of the switch that is not shown.
final class _LeftValues {
  skir.DataValue? _value;
  skir.DataValue? _formula;

  /// Remembers what [position] holds before something else takes its place.
  void keep(PortablePosition position) => position.holdsFormula
      ? _formula = position.value
      : _value = position.value;

  /// The formula that was at [position] before, or one that is still empty.
  skir.DataValue formulaAgain(PortablePosition position) {
    keep(position);
    return _formula ?? position.unfinishedFormula!;
  }

  /// The formula that takes the place of the value of [position].
  skir.DataValue formulaInstead(PortablePosition position) {
    _value = position.value;
    final unfinished = position.unfinishedFormula!;
    if (_formula case final before?) return before;
    final source = formulaGiving(position.value);
    if (source == null) return unfinished;
    return skir.DataValue.createNamed(
      actualType: unfinished.authoredActualType!,
      payload: skir.DataValue.createRecord(
        fields: [
          skir.FieldValue(
            name: "formula",
            value: formulaOf(skir.DataValue.wrapStringValue(source)),
          ),
        ],
      ),
    );
  }

  /// The value that takes the place of the formula of [position].
  skir.DataValue valueInstead(
    PortablePosition position,
    CheckedEditorCatalog catalog,
  ) {
    final source = position.value
        ?.authoredField("formula")
        ?.authoredField("source")
        ?.authoredString;
    final written = source != null && source.trim().isNotEmpty;
    final type = position.formulaCase?.arguments.firstOrNull;
    final given = written && type != null ? valueGivenBy(source, type) : null;
    // A formula that only is a value comes back as that value.
    _formula = written && given == null ? position.value : null;
    final empty = catalog.plainValue(position.schema);
    if (given == null) return _value ?? empty;
    return position.schema.varUse == null
        ? given
        : empty.withAuthoredPayload(
            skir.DataValue.createRecord(
              fields: [skir.FieldValue(name: "value", value: given)],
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

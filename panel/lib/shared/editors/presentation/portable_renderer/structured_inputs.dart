part of "../portable_presentation_renderer.dart";

/// How many kinds stand side by side. More of them are searched.
const _sideBySideAtMost = 3;

extension _PortableStructuredInputRendering
    on PortablePresentationNodeRenderer {
  Widget _renderTypedField(
    skir.TypedFieldElement element,
    PortablePresentationScope childScope,
  ) {
    final custom = element.presentation;
    if (custom == null) {
      return _diagnostic("The typed field has no presentation");
    }
    if (childScope.read(element.binding) == null) {
      return _diagnostic("The typed field binding is unavailable");
    }
    return PortablePresentationNodeRenderer(node: custom, scope: childScope);
  }

  Widget _renderPolymorphicInput(
    BuildContext context,
    skir.PolymorphicControl control,
    PortablePresentationScope childScope,
  ) {
    final current = childScope.read(control.control.binding);
    final actual = current?.authoredActualType;
    final creatorTypes = _creatorTypes(childScope, control.control.binding);
    final choices = control.concreteTypes.isEmpty
        ? _knownConcreteTypes(control.control.binding, childScope, actual)
        : control.concreteTypes.toList(growable: false);
    final selectedIndex = choices.indexWhere((candidate) {
      return switch (candidate.concreteType) {
        skir.TypeUse_namedWrapper(:final value) => value == actual,
        _ => false,
      };
    });
    final selected = selectedIndex < 0 ? null : choices[selectedIndex];
    if (current == null || choices.isEmpty) {
      return _diagnostic("Nothing on this server offers a kind for this yet.");
    }
    final nested = selected?.presentation == null
        ? null
        : childScope
              .withConfiguredValue(control.control.binding)
              // The kinds are offered right here.
              ?.withActivePresentation(_kindChoiceId);
    String choiceLabel(skir.ConcreteTypePresentation candidate) =>
        switch (_string(childScope, candidate.label)) {
          _ResolvedValue(:final value) => value,
          _ =>
            childScope.catalog?.typeUseName(candidate.concreteType) ??
                "Concrete type",
        };
    skir.TypeDisplay? displayOf(skir.ConcreteTypePresentation candidate) =>
        switch (candidate.concreteType) {
          skir.TypeUse_namedWrapper(:final value) =>
            childScope.catalog?.typeDisplay(value.definition),
          _ => null,
        };
    String? aboutOf(skir.ConcreteTypePresentation candidate) =>
        switch (displayOf(candidate)?.description.trim()) {
          null || "" => null,
          final about => about,
        };
    Future<void> chooseType(skir.TypeUse type) => childScope.executeAction(
      skir.EditorAction.wrapLocal(
        skir.LocalEditorAction.createChooseForm(
          target: control.control.binding,
          type: type,
        ),
      ),
    );
    Future<void> chooseArguments(skir.TypeDefinitionId definition) async {
      final type = await showTypeArgumentsPicker(
        context,
        title: "Choose a type",
        definition: definition,
        catalog: childScope.catalog!,
        creatorTypes: creatorTypes,
      );
      if (type != null && context.mounted) await chooseType(type);
    }

    Future<void> choose(skir.ConcreteTypePresentation candidate) async {
      if (candidate == selected) return;
      SteadyPlace.hold(context);
      final open = _openKind(candidate.concreteType, childScope.catalog);
      if (open != null) return chooseArguments(open);
      await chooseType(candidate.concreteType);
    }

    final arguments = switch ((selected?.concreteType, childScope.catalog)) {
      (skir.TypeUse_namedWrapper(:final value), final catalog?)
          when value.arguments.isNotEmpty && control.concreteTypes.isEmpty =>
        ChoiceWell(
          key: ValueKey("${node.nodeId}.argument"),
          icon: const Icon(Icons.category_outlined),
          label: "Type",
          value: value.arguments
              .map(
                (type) =>
                    catalog.typeUseName(type, nameOf: creatorTypes?.nameOf),
              )
              .join(", "),
          onPressed:
              childScope.enabled &&
                  !childScope.readOnly &&
                  childScope.canExecuteAction
              ? () => chooseArguments(value.definition)
              : null,
        ),
      _ => null,
    };

    // There is nothing to choose, so the value itself is edited right here.
    if (choices.length == 1 && nested != null) {
      final body = _configuredCollectionBody(
        selected!.presentation!,
        nested,
        control.appearance,
      );
      return _controlFrame(
        control.control,
        childScope,
        arguments == null
            ? body
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: _collectionSpacing(context, control.appearance),
                children: [arguments, body],
              ),
        renderPrefix: true,
      );
    }

    final enabled =
        childScope.enabled &&
        !childScope.readOnly &&
        childScope.canExecuteAction;
    final sideBySide = [
      for (final (index, candidate) in choices.indexed)
        Choice(
          value: index,
          label: choiceLabel(candidate),
          note: aboutOf(candidate),
        ),
    ];
    final spacing = _collectionSpacing(context, control.appearance);
    final about = selected == null ? null : aboutOf(selected);
    final fields = [
      ?arguments,
      if (nested != null)
        _configuredCollectionBody(
          selected!.presentation!,
          nested,
          control.appearance,
        ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _controlFrame(
          control.control,
          control.inputAppearance == null
              ? childScope
              : childScope.withAppearance(control.inputAppearance!),
          _actionAppearance(
            childScope,
            skir.ActionAppearance(
              appearance: control.inputAppearance,
              variant: null,
              tooltip: control.content?.operationTooltip,
            ),
            (context, look) {
              final style = _controlStyle(
                context,
                childScope,
                control.inputAppearance,
              );
              Widget search() => Button(
                key: ValueKey("${node.nodeId}.type"),
                label: selected == null
                    ? _entryPlaceholder(control.inputContent, childScope) ??
                          _operationText(
                            childScope,
                            control.content?.chooseLabel,
                            "Choose a type",
                          )
                    : choiceLabel(selected),
                tooltip: look.tooltip,
                icon: _operationGlyph(
                  control.content?.chooseIcon,
                  childScope,
                  selected == null
                      ? const Icon(Icons.category_outlined)
                      : ResourceIcon(
                          icon: displayOf(selected)?.icon,
                          standIn: const Icon(Icons.category_outlined),
                        ),
                ),
                trailing: const Icon(Icons.arrow_drop_down),
                size: _operationSize(control.content) ?? look.size,
                states: look.states,
                onPressed: enabled
                    ? () async {
                        if (choices.length == 1) {
                          return choose(choices.single);
                        }
                        final chosen = await showTypeSearch(
                          context,
                          searchHint: _operationText(
                            childScope,
                            control.searchHint,
                            "Search value types",
                          ),
                          candidates: choices,
                          entry: (candidate) => TypeSearchEntry(
                            id: choices.indexOf(candidate).toString(),
                            label: choiceLabel(candidate),
                            display: displayOf(candidate),
                            chosen: candidate == selected,
                          ),
                        );
                        if (chosen == null || !context.mounted) return;
                        await choose(chosen);
                      }
                    : null,
              );
              return _entryComposition(
                leading: _entryLeading(
                  context,
                  control.control,
                  control.inputContent,
                  childScope,
                  style,
                  null,
                ),
                trailing: _entrySuffix(control.inputContent, childScope),
                child: choices.length < 2 || choices.length > _sideBySideAtMost
                    ? search()
                    : LayoutBuilder(
                        builder: (context, constraints) =>
                            ChoiceBar.widthFor(context, sideBySide) >
                                constraints.maxWidth
                            ? search()
                            : _controlSurface(
                                style,
                                ChoiceBar<int>(
                                  key: ValueKey("${node.nodeId}.type"),
                                  selected: selectedIndex < 0
                                      ? null
                                      : selectedIndex,
                                  enabled: enabled,
                                  padding: style.padding,
                                  fill: style.look.shape.fill,
                                  choices: sideBySide,
                                  onSelected: (index) => choose(choices[index]),
                                ),
                              ),
                      ),
              );
            },
          ),
        ),
        // Another kind has other fields, so what is below makes room calmly.
        ChangingSize(
          duration: const Duration(milliseconds: 220),
          alignment: AlignmentDirectional.topStart,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (about != null)
                Padding(
                  padding: EdgeInsets.only(top: spacing),
                  child: Text(
                    about,
                    style: context.theme.textTheme.bodySmall?.copyWith(
                      color: Surface.secondaryForegroundOf(context),
                    ),
                  ),
                ),
              for (final part in fields)
                Padding(
                  // What is said about the kind belongs to the choice above it.
                  padding: EdgeInsets.only(
                    top: about == null ? spacing : context.spacing.space4,
                  ),
                  child: part,
                ),
            ],
          ),
        ),
      ],
    );
  }

  /// The kind [type] is when its type arguments are still to be chosen.
  skir.TypeDefinitionId? _openKind(
    skir.TypeUse type,
    CheckedEditorCatalog? catalog,
  ) => switch (type) {
    skir.TypeUse_namedWrapper(:final value)
        when value.arguments.isEmpty &&
            (catalog
                    ?.published(value.definition)
                    ?.definition
                    .parameters
                    .isNotEmpty ??
                false) =>
      value.definition,
    _ => null,
  };

  /// The kinds a value at [reference] can be. Each shows by its own
  /// default presentation, but one without fields is all said by its name.
  List<skir.ConcreteTypePresentation> _knownConcreteTypes(
    skir.BindingRef reference,
    PortablePresentationScope childScope,
    skir.NamedTypeUse? actual,
  ) {
    final catalog = childScope.catalog;
    final declared = childScope.expectedType(reference).withoutNullableWrappers;
    if (catalog == null || declared is! skir.TypeUse_namedWrapper) {
      return const [];
    }
    String nameOf(skir.NamedTypeUse use) =>
        catalog.typeUseName(skir.TypeUse.wrapNamed(use));
    final offered = catalog.kindsOf(declared.value, holding: actual);
    // A few are read at a glance, many are looked up by name.
    final kinds = offered.length > _sideBySideAtMost
        ? offered.sortedBy(nameOf)
        : offered;
    return [
      for (final use in kinds)
        skir.ConcreteTypePresentation(
          concreteType: skir.TypeUse.wrapNamed(use),
          label: skir.ExpressionNode.wrapLiteral(
            skir.DataValue.wrapStringValue(
              catalog.typeDefinitionName(use.definition),
            ),
          ),
          presentation: catalog.isUnit(use.definition)
              ? null
              : skir.PresentationNode(
                  nodeId: "${node.nodeId}.value",
                  properties: skir.PresentationProperties.defaultInstance,
                  element: skir.PresentationElement.createDefaultPresentation(
                    control: _generatedControl(
                      skir.BindingRef(
                        bindingId: configuredValueBindingId,
                        path: editorRootPath,
                      ),
                    ),
                    presentationId: null,
                  ),
                  header: null,
                ),
        ),
    ];
  }

  Widget _renderRecordInput(
    skir.RecordControl recordControl,
    PortablePresentationScope childScope,
  ) {
    final custom = recordControl.fieldPresentation;
    if (custom == null) {
      return _diagnostic("The record control has no field presentation");
    }
    if (childScope.read(recordControl.control.binding) == null) {
      return _diagnostic("The record control binding is unavailable");
    }
    final fields = _configuredCollectionBody(
      custom,
      childScope,
      recordControl.appearance,
    );
    return _controlFrame(
      recordControl.control,
      childScope,
      _isGrouped(recordControl, childScope)
          ? _NestedFields(child: fields)
          : fields,
      renderPrefix: true,
    );
  }

  /// Whether a generated record needs a sign of what belongs to it. Numbers
  /// side by side already read as one.
  bool _isGrouped(skir.RecordControl record, PortablePresentationScope scope) {
    if (scope.associationFor(record.control).label == null) return false;
    final selection = _selectionFor(record.control.binding, scope);
    final fields = selection == null ? null : scope.catalog?.fields(selection);
    return fields != null &&
        fields.any(
          (field) => !scope.isPlainNumber(
            record.control.binding._field(field.template.key),
          ),
        );
  }

  /// A value that may be left out. The switch at the end of its label says
  /// whether it is there, and turning it on starts one.
  Widget _renderNullableInput(
    skir.NullableControl nullable,
    PortablePresentationScope childScope,
  ) {
    final control = nullable.control;
    final value = nullable.valuePresentation;
    // What cannot be left out needs no switch.
    if (childScope.expectedType(control.binding) case final type?
        when type is! skir.TypeUse_nullableWrapper && value != null) {
      return PortablePresentationNodeRenderer(node: value, scope: childScope);
    }
    final current = childScope.read(control.binding);
    if (current == null) {
      return _diagnostic("The nullable control binding is unavailable");
    }
    final present = current.authoredPayload != skir.DataValue.null_;
    final association = childScope.associationFor(control);
    final detail = switch (present ? nullable.clearLabel : nullable.emptyText) {
      final text? => _operationText(childScope, text, ""),
      null => "",
    };
    void change(bool wanted) => childScope.write(
      control.binding,
      wanted ? _startOf(control.binding, childScope) : skir.DataValue.null_,
    );
    return LabelEnd(
      label: association.label,
      end: Switch(
        value: present,
        semanticLabel: association.semanticLabel ?? association.label,
        onChanged: childScope.canExecuteAction ? change : null,
      ),
      child: _controlAssociation(
        control,
        childScope,
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (detail.isNotEmpty)
              Builder(
                builder: (context) {
                  final words = Text(
                    detail,
                    style: context.theme.textTheme.bodySmall?.copyWith(
                      color: context.colors.contentSecondary,
                    ),
                  );
                  // Without a label it stands on the line of the switch.
                  return association.label == null
                      ? FirstLine(
                          child: SizedBox(width: double.infinity, child: words),
                        )
                      : words;
                },
              ),
            if (present && value != null)
              PortablePresentationNodeRenderer(
                node: value,
                scope: childScope.withOpened(control.binding),
              ),
          ],
        ),
      ),
    );
  }

  /// What a value that was left out starts as.
  skir.DataValue _startOf(
    skir.BindingRef reference,
    PortablePresentationScope scope,
  ) {
    final type = scope.expectedType(reference);
    return switch (type) {
      skir.TypeUse_nullableWrapper(:final value) =>
        scope.catalog?.plainValue(value.value) ?? skir.DataValue.unfilled,
      _ => skir.DataValue.unfilled,
    };
  }

  Widget _renderNamed(
    skir.NamedControl control,
    PortablePresentationScope childScope,
  ) => PortableNamedControlHost(
    control: control,
    bindings: childScope.bindings,
    setBinding: childScope.apply,
    unavailableBuilder: (context, message) => _diagnostic(message),
    builder: (context, customPresentation, payload) {
      if (customPresentation == null) {
        return _diagnostic("The named control has no payload presentation");
      }
      return _controlFrame(
        control.control,
        childScope,
        _configuredCollectionBody(
          customPresentation,
          childScope,
          control.appearance,
        ),
        renderPrefix: true,
      );
    },
  );

  Widget _configuredCollectionBody(
    skir.PresentationNode body,
    PortablePresentationScope scope,
    skir.CollectionAppearance? appearance,
  ) {
    if (appearance == null) {
      return PortablePresentationNodeRenderer(node: body, scope: scope);
    }
    return Builder(
      builder: (context) {
        Widget decorate(skir.PresentationNode item, Widget child) =>
            appearance.looksItems
            ? _collectionSurface(
                context,
                appearance,
                scope,
                item,
                Padding(
                  padding: appearance.itemPadding == null
                      ? EdgeInsets.zero
                      : _presentationInsets(appearance.itemPadding),
                  child: child,
                ),
              )
            : child;
        final content = body.element;
        if (body.header == null &&
            content is skir.PresentationElement_childrenWrapper) {
          final renderer = PortablePresentationNodeRenderer(
            node: body,
            scope: scope,
          );
          final indexed = scope.authoredIndex == null
              ? scope.withAuthoredLayout(body)
              : scope;
          final enabled = _boolean(
            indexed,
            body.properties.enabledIf,
            fallback: true,
          );
          if (enabled case _ResolvedFailure(:final message)) {
            return _diagnostic(message);
          }
          final available = (enabled as _ResolvedValue<bool>).value;
          final nested = indexed
              .withReadOnly(body.properties.readOnly)
              .withEnabled(available);
          final axis = switch (content.value) {
            skir.ChildrenElement_columnWrapper(:final value) => renderer._axis(
              context,
              value,
              nested,
              vertical: true,
              fillAvailableSpace: false,
              spacing: appearance.itemSpacing,
              decorateItem: decorate,
            ),
            skir.ChildrenElement_rowWrapper(:final value) => renderer._axis(
              context,
              value,
              nested,
              vertical: false,
              fillAvailableSpace: false,
              spacing: appearance.itemSpacing,
              decorateItem: decorate,
            ),
            _ => null,
          };
          return axis == null
              ? decorate(body, renderer)
              : renderer._renderNode(
                  context,
                  content,
                  nested,
                  available,
                  renderedContent: axis,
                );
        }
        return decorate(
          body,
          PortablePresentationNodeRenderer(node: body, scope: scope),
        );
      },
    );
  }
}

/// A label with a quieter line below it.

part of "../portable_presentation_renderer.dart";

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
      return _diagnostic("The selected concrete type is unavailable");
    }
    final nested = selected?.presentation == null
        ? null
        : childScope.withConfiguredValue(control.control.binding);
    String choiceLabel(skir.ConcreteTypePresentation candidate) =>
        switch (_string(childScope, candidate.label)) {
          _ResolvedValue(:final value) => value,
          _ =>
            childScope.catalog?.typeUseName(candidate.concreteType) ??
                "Concrete type",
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
      final open = _openKind(candidate.concreteType, childScope.catalog);
      if (open != null) return chooseArguments(open);
      await chooseType(candidate.concreteType);
    }

    final arguments = switch ((selected?.concreteType, childScope.catalog)) {
      (skir.TypeUse_namedWrapper(:final value), final catalog?)
          when value.arguments.isNotEmpty && control.concreteTypes.isEmpty =>
        OutlinedButton.icon(
          key: ValueKey("${node.nodeId}.argument"),
          icon: const Icon(Icons.category_outlined),
          label: Align(
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              value.arguments
                  .map(
                    (type) =>
                        catalog.typeUseName(type, nameOf: creatorTypes?.nameOf),
                  )
                  .join(", "),
            ),
          ),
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: _collectionSpacing(context, control.appearance),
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
            (context, states, buttonStyle, style) => _entryComposition(
              leading: _entryLeading(
                context,
                control.control,
                control.inputContent,
                childScope,
                style,
                null,
              ),
              trailing: _entrySuffix(control.inputContent, childScope),
              child: choices.length >= 2 && choices.length <= 3
                  ? _controlSurface(
                      style,
                      SlidingChoiceControl<int>(
                        key: ValueKey("${node.nodeId}.type"),
                        selected: selectedIndex < 0 ? null : selectedIndex,
                        enabled: enabled,
                        padding: style.padding,
                        backgroundColor: style.decoration.fillColor,
                        children: {
                          for (final (index, candidate) in choices.indexed)
                            index: Text(
                              choiceLabel(candidate),
                              style: style.valueStyle,
                            ),
                        },
                        onSelected: (index) async {
                          if (index != null) await choose(choices[index]);
                        },
                      ),
                    )
                  : OutlinedButton.icon(
                      key: ValueKey("${node.nodeId}.type"),
                      statesController: states,
                      style:
                          _operationButtonStyle(control.content)
                              ?.merge(buttonStyle) ??
                          buttonStyle,
                      icon: _operationGlyph(
                        control.content?.chooseIcon,
                        childScope,
                        const Icon(Icons.category_outlined),
                      ),
                      label: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: Text(
                          selected == null
                              ? _entryPlaceholder(
                                      control.inputContent,
                                      childScope,
                                    ) ??
                                    _operationText(
                                      childScope,
                                      control.content?.chooseLabel,
                                      "Choose a type",
                                    )
                              : choiceLabel(selected),
                        ),
                      ),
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
                                id: (candidate) =>
                                    choices.indexOf(candidate).toString(),
                                label: choiceLabel,
                                display: (candidate) =>
                                    switch (candidate.concreteType) {
                                      skir.TypeUse_namedWrapper(:final value) =>
                                        childScope.catalog?.typeDisplay(
                                          value.definition,
                                        ),
                                      _ => null,
                                    },
                              );
                              if (chosen == null || !context.mounted) return;
                              await choose(chosen);
                            }
                          : null,
                    ),
            ),
          ),
        ),
        ?arguments,
        if (nested != null)
          _configuredCollectionBody(
            selected!.presentation!,
            nested,
            control.appearance,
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

  /// The kinds a value at [reference] can be. A field of one kind alone has
  /// only that one, also in the presentation of its open type, which shows it
  /// too. Otherwise every record type the catalog knows for the type declared
  /// at [reference], by name, each shown by its own default presentation, so a
  /// type another extension adds is a choice too. As when creating a value, a
  /// type without fields is not offered. One with type arguments of its own has
  /// those of [actual], or none while they are still to be chosen.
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
    final uses = catalog.hasKinds(declared.value.definition)
        ? [
            for (final selection in catalog.concreteRecordSelections(
              selectionOfUse(declared.value),
            ))
              if (catalog.completeUse(selection) case final complete?) ...[
                if (catalog.isReadableAs(
                  skir.TypeUse.wrapNamed(complete),
                  declared,
                ))
                  skir.TypeUse.wrapNamed(complete),
              ] else if (catalog.selected(selection)?.definition.id
                  case final kind?)
                if (actual != null && kind == actual.definition)
                  skir.TypeUse.wrapNamed(actual)
                else
                  skir.TypeUse.createNamed(
                    definition: kind,
                    arguments: const [],
                  ),
          ]
        : [declared];
    return [
      for (final use in uses.sortedBy(catalog.typeUseName))
        skir.ConcreteTypePresentation(
          concreteType: use,
          label: skir.ExpressionNode.wrapLiteral(
            skir.DataValue.wrapStringValue(
              catalog.typeDefinitionName(
                (use as skir.TypeUse_namedWrapper).value.definition,
              ),
            ),
          ),
          presentation: skir.PresentationNode(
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
    return _controlFrame(
      recordControl.control,
      childScope,
      _configuredCollectionBody(custom, childScope, recordControl.appearance),
      renderPrefix: true,
    );
  }

  Widget _renderNullableInput(
    skir.NullableControl nullable,
    PortablePresentationScope childScope,
  ) {
    final current = childScope.read(nullable.control.binding);
    if (current == null) {
      return _diagnostic("The nullable control binding is unavailable");
    }
    final isNull = current.authoredPayload == skir.DataValue.null_;
    if (isNull) {
      return _compositeControlContent(
        nullable.control,
        childScope,
        SwitchListTile(
          value: false,
          title: _fieldLabel(nullable.control, childScope),
          subtitle: Text(
            _operationText(childScope, nullable.emptyText, "No value"),
          ),
          onChanged: null,
        ),
      );
    }
    final custom = nullable.valuePresentation;
    return _compositeControlContent(
      nullable.control,
      childScope,
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SwitchListTile(
            value: true,
            title: _fieldLabel(nullable.control, childScope),
            subtitle: nullable.clearLabel == null
                ? null
                : Text(
                    _operationText(
                      childScope,
                      nullable.clearLabel,
                      "Clear value",
                    ),
                  ),
            onChanged: childScope.enabled && !childScope.readOnly
                ? (_) => childScope.write(
                    nullable.control.binding,
                    skir.DataValue.null_,
                  )
                : null,
          ),
          if (custom != null)
            PortablePresentationNodeRenderer(node: custom, scope: childScope),
        ],
      ),
    );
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
            _collectionSurface(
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
            );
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
              value,
              nested,
              vertical: true,
              fillAvailableSpace: false,
              spacing: appearance.itemSpacing,
              decorateItem: decorate,
            ),
            skir.ChildrenElement_rowWrapper(:final value) => renderer._axis(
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

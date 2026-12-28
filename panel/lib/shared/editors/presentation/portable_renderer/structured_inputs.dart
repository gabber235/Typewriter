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
    final choices = control.concreteTypes.isEmpty
        ? _knownConcreteTypes(control.control.binding, childScope)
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
    Future<void> choose(skir.ConcreteTypePresentation candidate) async {
      if (candidate == selected) return;
      await childScope.executeAction(
        skir.EditorAction.wrapLocal(
          skir.LocalEditorAction.createChooseForm(
            target: control.control.binding,
            type: candidate.concreteType,
          ),
        ),
      );
    }

    // There is nothing to choose, so the value itself is edited right here.
    if (choices.length == 1 && nested != null) {
      return _controlFrame(
        control.control,
        childScope,
        _configuredCollectionBody(
          selected!.presentation!,
          nested,
          control.appearance,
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
            (context, look) {
              final style = _controlStyle(
                context,
                childScope,
                control.inputAppearance,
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
                child: choices.length >= 2 && choices.length <= 3
                    ? _controlSurface(
                        style,
                        ChoiceBar<int>(
                          key: ValueKey("${node.nodeId}.type"),
                          selected: selectedIndex < 0 ? null : selectedIndex,
                          enabled: enabled,
                          padding: style.padding,
                          fill: style.look.shape.fill,
                          choices: [
                            for (final (index, candidate) in choices.indexed)
                              Choice(
                                value: index,
                                label: choiceLabel(candidate),
                              ),
                          ],
                          onSelected: (index) => choose(choices[index]),
                        ),
                      )
                    : Button(
                        key: ValueKey("${node.nodeId}.type"),
                        label: selected == null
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
                        tooltip: look.tooltip,
                        icon: _operationGlyph(
                          control.content?.chooseIcon,
                          childScope,
                          const Icon(Icons.category_outlined),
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
                                  id: (candidate) =>
                                      choices.indexOf(candidate).toString(),
                                  label: choiceLabel,
                                  display: (candidate) =>
                                      switch (candidate.concreteType) {
                                        skir.TypeUse_namedWrapper(
                                          :final value,
                                        ) =>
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
              );
            },
          ),
        ),
        if (nested != null)
          _configuredCollectionBody(
            selected!.presentation!,
            nested,
            control.appearance,
          ),
      ],
    );
  }

  /// The kinds a value at [reference] can be. A field of one kind alone has
  /// only that one, also in the presentation of its open type, which shows it
  /// too. Otherwise every record type the catalog knows for the type declared
  /// at [reference], by name, each shown by its own default presentation, so a
  /// type another extension adds is a choice too. As when creating a value, a
  /// type without fields is not offered; nor is one whose arguments are still
  /// to be chosen.
  List<skir.ConcreteTypePresentation> _knownConcreteTypes(
    skir.BindingRef reference,
    PortablePresentationScope childScope,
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
              if (catalog.completeUse(selection) case final complete?)
                skir.TypeUse.wrapNamed(complete),
          ].where((use) => catalog.isReadableAs(use, declared))
        : [declared];
    return [
      for (final use in uses.sortedBy(catalog.typeUseName))
        skir.ConcreteTypePresentation(
          concreteType: use,
          label: skir.ExpressionNode.wrapLiteral(
            skir.DataValue.wrapStringValue(catalog.typeUseName(use)),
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
        Switch(
          value: false,
          label: _switchLabel(
            _fieldLabel(nullable.control, childScope),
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
          Switch(
            value: true,
            label: _switchLabel(
              _fieldLabel(nullable.control, childScope),
              nullable.clearLabel == null
                  ? null
                  : _operationText(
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
Widget _switchLabel(Widget? label, String? detail) => Builder(
  builder: (context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      ?label,
      if (detail != null)
        Text(
          detail,
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: context.colors.contentSecondary),
        ),
    ],
  ),
);

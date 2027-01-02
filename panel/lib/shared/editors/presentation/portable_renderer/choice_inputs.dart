part of "../portable_presentation_renderer.dart";

/// Toggle, choice, select and enum controls.
extension _PortableChoiceInputRendering on PortablePresentationNodeRenderer {
  Widget _renderToggleInput(
    skir.ToggleControl input,
    PortablePresentationScope scope,
  ) {
    final current = scope.read(input.control.binding)?.authoredPayload;
    if (current != skir.DataValue.unfilled &&
        current is! skir.DataValue_booleanWrapper) {
      return _diagnostic("The toggle binding is unavailable");
    }
    final selected = current is skir.DataValue_booleanWrapper
        ? current.value
        : null;
    final options = input.options;
    final labels = {
      true: _controlString(options?.trueLabel, scope) ?? "On",
      false: _controlString(options?.falseLabel, scope) ?? "Off",
    };
    if (selected != null &&
        options == null &&
        input.appearance == null &&
        scope.associationFor(input.control).prefix == null) {
      if (scope.associationFor(input.control) case ResolvedFieldAssociation(
        :final label?,
        :final semanticLabel,
      )) {
        return Builder(
          builder: (context) =>
              label.trim() == _PortableHeaderTitle.maybeOf(context)?.trim()
              ? _toggleWithWords(input, scope, labels, selected)
              : _toggleOnLabel(
                  input.control,
                  scope,
                  label: label,
                  semanticLabel: semanticLabel ?? label,
                  value: selected,
                ),
        );
      }
    }
    return _toggleWithWords(input, scope, labels, selected);
  }

  /// A plain yes or no is one line: what it is about, and the switch.
  Widget _toggleOnLabel(
    skir.BoundControl control,
    PortablePresentationScope scope, {
    required String label,
    required String semanticLabel,
    required bool value,
  }) => LabelEnd(
    label: label,
    end: Switch(
      value: value,
      semanticLabel: semanticLabel,
      onChanged: scope.enabled && !scope.readOnly
          ? (value) => scope.writePayload(
              control.binding,
              skir.DataValue.wrapBoolean(value),
            )
          : null,
    ),
    child: _controlFrame(
      control,
      scope,
      const SizedBox.shrink(),
      labelsInput: true,
    ),
  );

  Widget _toggleWithWords(
    skir.ToggleControl input,
    PortablePresentationScope scope,
    Map<bool, String> labels,
    bool? selected,
  ) {
    final options = input.options;
    return _controlFrame(
      input.control,
      input.appearance == null
          ? scope
          : scope.withAppearance(input.appearance!),
      _PortableControlInteraction(
        scope: scope,
        builder: (context, states, reportInvalid) {
          final style = _controlStyle(context, scope, input.appearance);
          final colors = PresentationValueEnvironment.of(context);
          Color? resolve(skir.PresentationColor? color) =>
              color == null ? null : colors.resolve(color, scope);
          final enabled = scope.enabled && !scope.readOnly;
          final labelLeads = options?.position != skir.TogglePosition.leading;
          final title = Text(
            labels[selected] ?? "Choose a value",
            style: style.valueStyle,
            textAlign: style.alignment,
          );
          void change(bool value) => scope.writePayload(
            input.control.binding,
            skir.DataValue.wrapBoolean(value),
          );

          final interactivePrefix = _interactiveAdornment(
            scope.associationFor(input.control).prefix?.node,
          );
          final prefix = interactivePrefix
              ? null
              : _controlPrefix(input.control, scope);
          final label = prefix == null
              ? title
              : Row(
                  spacing: context.spacing.space2,
                  children: [
                    prefix,
                    Expanded(child: title),
                  ],
                );
          return _controlSurface(
            style,
            _entryComposition(
              leading: interactivePrefix
                  ? scope.associationFor(input.control).prefix!.render(scope)
                  : null,
              child:
                  selected == null &&
                      options?.presentation != skir.TogglePresentation.checkbox
                  ? ChoiceControl<bool>(
                      choices: [
                        for (final MapEntry(key: value, value: label)
                            in labels.entries)
                          Choice(value: value, label: label),
                      ],
                      selected: null,
                      enabled: enabled,
                      initialization: SelectionInitializationPolicy.explicit,
                      onSelected: change,
                    )
                  : options?.presentation == skir.TogglePresentation.checkbox
                  ? Checkbox(
                      statesController: states,
                      value: selected ?? false,
                      mixed: selected == null,
                      label: label,
                      labelLeads: labelLeads,
                      padding: style.padding,
                      color: resolve(options?.trackColor),
                      tickColor: resolve(options?.checkColor),
                      onChanged: enabled ? change : null,
                    )
                  : Switch(
                      statesController: states,
                      value: selected!,
                      label: label,
                      labelLeads: labelLeads,
                      padding: style.padding,
                      trackColor: resolve(options?.trackColor),
                      knobColor: resolve(options?.thumbColor),
                      onChanged: enabled ? change : null,
                    ),
            ),
          );
        },
      ),
    );
  }

  Widget _renderChoice({
    required skir.BoundControl control,
    required PortablePresentationScope scope,
    required List<({String id, String label, skir.DataValue value})> choices,
    skir.InputAppearance? appearance,
    skir.InputContent? content,
    skir.PopupAppearance? popup,
    skir.SelectInteractionOptions? options,
    bool allowCustom = false,
  }) {
    final read = scope.read(control.binding);
    final current = read?.authoredPayload;
    if (current == null) {
      return _diagnostic("The choice binding is unavailable");
    }
    if (allowCustom &&
        (options?.queryBinding == null || options?.customValue == null)) {
      return _diagnostic(
        "Custom choice values require a query binding and value expression",
      );
    }
    if (allowCustom &&
        (options?.presentation == skir.ChoicePresentation.segmented ||
            options?.presentation == skir.ChoicePresentation.radio)) {
      return _diagnostic("Custom choice values need an editable dropdown");
    }
    // A named choice, such as an enum case, is told apart by its actual type,
    // since every enum case shares the unit payload.
    final selected = choices
        .where(
          (choice) => choice.value is skir.DataValue_namedWrapper
              ? choice.value == read
              : choice.value.authoredPayload == current,
        )
        .firstOrNull
        ?.id;
    return _controlFrame(
      control,
      appearance == null ? scope : scope.withAppearance(appearance),
      _PortableControlInteraction(
        scope: scope,
        builder: (context, states, reportInvalid) {
          final selectedAppearance = options?.selectedTextStyle == null
              ? null
              : (skir.InputAppearance.mutable()
                      ..valueStyle = options!.selectedTextStyle)
                    .toFrozen();
          final style = _controlStyle(
            context,
            appearance == null ? scope : scope.withAppearance(appearance),
            selectedAppearance,
          );
          final enabled = scope.enabled && !scope.readOnly;
          final overrides = options?.optionOverrides;
          bool available(String id) {
            final expression = overrides
                ?.where((option) => option.optionId == id)
                .firstOrNull
                ?.enabledIf;
            return expression == null ||
                switch (_boolean(scope, expression)) {
                  _ResolvedValue(:final value) => value,
                  _ => false,
                };
          }

          Choice<String> offer(
            ({String id, String label, skir.DataValue value}) choice,
          ) {
            final override = overrides
                ?.where((option) => option.optionId == choice.id)
                .firstOrNull;
            return Choice(
              value: choice.id,
              label: choice.label,
              enabled: available(choice.id),
              note: available(choice.id)
                  ? null
                  : _controlString(override?.disabledReason, scope),
              content: override?.content == null
                  ? null
                  : PortablePresentationNodeRenderer(
                      node: override!.content!,
                      scope: scope,
                    ),
            );
          }

          final offers = [for (final choice in choices) offer(choice)];

          void choose(String id) {
            final choice = choices
                .where((choice) => choice.id == id)
                .firstOrNull;
            if (choice != null && available(choice.id)) {
              scope.write(control.binding, choice.value);
            }
          }

          final adornments = _EntryAdornments(
            context,
            control,
            content,
            scope,
            style,
            null,
          );
          Widget choiceSurface(Widget child) => _controlSurface(
            style,
            _entryComposition(
              child: child,
              leading: adornments.leading,
              trailing: adornments.suffix,
            ),
          );
          final presentation = options?.presentation;
          final segmented =
              presentation == skir.ChoicePresentation.segmented ||
              !allowCustom &&
                  (presentation == null ||
                      presentation == skir.ChoicePresentation.automatic) &&
                  choices.length >= 2 &&
                  choices.length <= 3;
          if (segmented) {
            return choiceSurface(
              ChoiceBar<String>(
                selected: selected,
                enabled: enabled,
                semanticLabel: _inputSemanticLabel(context, control, scope),
                padding: style.padding,
                fill: style.look.shape.fill,
                radius: style.look.shape.radius,
                choices: offers,
                onSelected: choose,
              ),
            );
          }
          if (presentation == skir.ChoicePresentation.radio) {
            return choiceSurface(
              RadioList<String>(
                selected: selected,
                enabled: enabled,
                padding: style.padding,
                onSelected: choose,
                options: [
                  for (final offer in offers)
                    RadioOption(
                      value: offer.value,
                      label:
                          offer.content ??
                          Text(
                            offer.label,
                            style: style.valueStyle,
                            textAlign: style.alignment,
                          ),
                      detail: offer.note == null || offer.enabled
                          ? null
                          : Text(offer.note!),
                      enabled: offer.enabled,
                    ),
                ],
              ),
            );
          }
          final colors = PresentationValueEnvironment.of(context);
          final menuHeight = _number(scope, options?.maximumMenuHeight);
          if (options?.maximumMenuHeight != null &&
              (menuHeight == null || !menuHeight.isFinite || menuHeight <= 0)) {
            return _diagnostic(
              "Choice menu height must be a positive finite number",
            );
          }
          final popupConstraints = _popupConstraints(scope, popup);
          final shape = _popupShape(context, scope, popup);
          final dropdown = Dropdown<String>(
            key: ValueKey("${node.nodeId}.input"),
            choices: offers,
            selected: selected,
            enabled: enabled,
            initialization: SelectionInitializationPolicy.explicit,
            searchable: options?.filtering,
            statesController: states,
            semanticLabel: _inputSemanticLabel(context, control, scope),
            semanticHint: scope.associationFor(control).description,
            look: style.look.copyWith(
              hint: _entryPlaceholder(content, scope),
              leading: adornments.insideLeading,
              trailing: adornments.insideTrailing,
            ),
            list: DropdownListLook(
              color: popup?.fill == null
                  ? null
                  : colors.resolve(popup!.fill!, scope),
              shape: shape,
              padding: popup?.padding == null
                  ? null
                  : _presentationInsets(popup!.padding),
              width: switch (popupConstraints) {
                final constraints? when constraints.maxWidth.isFinite =>
                  constraints.maxWidth,
                final constraints? when constraints.minWidth > 0 =>
                  constraints.minWidth,
                _ => null,
              },
              height:
                  menuHeight ??
                  switch (popupConstraints?.maxHeight) {
                    final height? when height.isFinite => height,
                    _ => null,
                  },
            ),
            onSelected: choose,
            onTyped: !allowCustom
                ? null
                : (query) {
                    final result = scope
                        .declare(
                          options!.queryBinding!,
                          skir.DataValue.wrapStringValue(query),
                        )
                        .evaluate(options.customValue!);
                    if (result is PortableExpressionAvailable) {
                      scope.write(control.binding, result.value);
                    }
                  },
          );
          return adornments.around(dropdown);
        },
      ),
      beside: options?.presentation == skir.ChoicePresentation.radio
          ? null
          : (context) => choices.length > 3 || allowCustom
                ? _wide(184)(context)
                : max(
                    _wide(96)(context),
                    ChoiceBar.widthFor(context, [
                      for (final choice in choices)
                        Choice(value: choice.id, label: choice.label),
                    ]),
                  ),
    );
  }

  Widget _renderSelectInput(
    skir.SelectControl input,
    PortablePresentationScope scope,
  ) {
    final choices = <({String id, String label, skir.DataValue value})>[];
    for (final option in input.options) {
      final label = _string(scope, option.label);
      final value = scope.evaluate(option.value);
      if (label is _ResolvedValue<String> &&
          value is PortableExpressionAvailable) {
        choices.add((
          id: option.optionId,
          label: label.value,
          value: value.value,
        ));
      }
    }
    final configuredOptions =
        (input.optionsConfig ?? skir.SelectInteractionOptions.defaultInstance)
            .toMutable();
    final authoredOverrides =
        input.optionsConfig?.optionOverrides ??
        const <skir.ChoiceOptionAppearance>[];
    configuredOptions.optionOverrides = [
      for (final option in input.options)
        () {
          final override = authoredOverrides
              .where((item) => item.optionId == option.optionId)
              .firstOrNull;
          return skir.ChoiceOptionAppearance(
            optionId: option.optionId,
            content: override?.content ?? option.content,
            enabledIf: override?.enabledIf ?? option.enabledIf,
            disabledReason: override?.disabledReason ?? option.disabledReason,
          );
        }(),
    ];
    return _renderChoice(
      control: input.control,
      scope: scope,
      choices: choices,
      appearance: input.appearance,
      content: input.content,
      popup: input.popup,
      options: configuredOptions.toFrozen(),
      allowCustom: input.allowCustomValue,
    );
  }

  Widget _renderEnumInput(
    skir.EnumControl input,
    PortablePresentationScope childScope,
  ) {
    final control = input.control;
    final current = childScope.read(control.binding);
    final payload = current?.authoredPayload;
    final selected = current?.enumCaseName;
    final actual =
        current?.authoredActualType ??
        switch (childScope
            .expectedType(control.binding)
            .withoutNullableWrappers) {
          skir.TypeUse_namedWrapper(:final value) => value,
          _ => null,
        };
    final owner = actual == null
        ? null
        : skir.NamedTypeUse(
            definition: actual.definition.memberOwner ?? actual.definition,
            arguments: const [],
          );
    final cases = owner == null
        ? const <String>[]
        : childScope.catalog?.enumCases(owner.definition) ?? const <String>[];
    if (current == null ||
        (selected == null && payload != skir.DataValue.unfilled) ||
        cases.isEmpty) {
      return _diagnostic("The enumeration binding is unavailable");
    }
    return _renderChoice(
      control: control,
      scope: childScope,
      choices: [
        for (final value in cases)
          (
            id: value,
            label: childScope.catalog!.enumCaseLabel(owner!.definition, value),
            value: skir.DataValue.createNamed(
              actualType: owner.member(value),
              payload: skir.DataValue.unit,
            ),
          ),
      ],
      appearance: input.appearance,
      content: input.content,
      popup: input.popup,
      options: input.options,
    );
  }
}

part of "../portable_presentation_renderer.dart";

/// The color control.
extension _PortableColorInputRendering on PortablePresentationNodeRenderer {
  Widget _renderColorInput(
    BuildContext context,
    skir.ColorControl input,
    PortablePresentationScope scope,
  ) {
    final payload = scope.read(input.control.binding)?.authoredPayload;
    final color = payload?.asColorOrNull;
    if (payload == null ||
        color == null && payload != skir.DataValue.unfilled) {
      return _diagnostic("The color binding is unavailable");
    }
    final options = input.options;
    ColorFieldFormat format(Object? value) => switch (value) {
      final value
          when value == skir.ColorEditingRepresentation.rgb ||
              value == skir.ColorPickerFormat.rgb =>
        ColorFieldFormat.rgb,
      final value
          when value == skir.ColorEditingRepresentation.hsl ||
              value == skir.ColorPickerFormat.hsl =>
        ColorFieldFormat.hsl,
      _ => ColorFieldFormat.hex,
    };
    final editingFormat = format(options?.editingRepresentation);
    String encode(Color value) => value.toEditorColorText(
      format: editingFormat,
      includeAlpha: input.includeAlpha,
    );
    final swatches = options?.offeredSwatches == null
        ? null
        : scope.evaluate(options!.offeredSwatches!);
    final offered = switch (swatches) {
      PortableExpressionAvailable(
        value: skir.DataValue_listValueWrapper(:final value) ||
            skir.DataValue_setValueWrapper(:final value),
      ) =>
        [for (final item in value.items) item.value.asColorOrNull?.argbValue],
      null => <int?>[],
      _ => throw const FormatException(
        "Offered colors must produce a sequence",
      ),
    };
    if (offered.any((color) => color == null)) {
      return _diagnostic("An offered color is invalid");
    }
    return _controlFrame(
      input.control,
      input.appearance == null
          ? scope
          : scope.withAppearance(input.appearance!),
      _PortableEntryEditing(
        key: _entryKey(scope, input.control.binding),
        scope: scope,
        control: input.control,
        mappings: input.mappings,
        validate: (value) => value.asColorOrNull == null
            ? "The completion color must be unsigned ARGB32"
            : null,
        parse: (text) => text.isEmpty
            ? skir.DataValue.unfilled
            : parseEditorColorText(
                text,
                format: editingFormat,
                includeAlpha: input.includeAlpha,
              ).asValue,
        builder: (context, write, complete, mutate) =>
            _PortableControlInteraction(
              scope: scope,
              builder: (context, states, reportInvalid) {
                final style = _controlStyle(context, scope, input.appearance);
                final adornments = _EntryAdornments(
                  context,
                  input.control,
                  input.content,
                  scope,
                  style,
                  Icons.palette,
                );
                final field = ColorPickerField(
                  semanticLabel: _inputSemanticLabel(
                    context,
                    input.control,
                    scope,
                  ),
                  semanticHint: scope.associationFor(input.control).description,
                  showDefaultIcon:
                      !adornments.leadingStandsOut &&
                      input.content?.leading != skir.InputAdornment.none,
                  key: ValueKey("${node.nodeId}.input"),
                  color: color,
                  includeAlpha: input.includeAlpha,
                  editingFormat: editingFormat,
                  showSwatch: options?.showSwatch ?? true,
                  parts: ColorPickerParts(
                    format: options?.pickerFormat == null
                        ? null
                        : format(options!.pickerFormat),
                    formats: options?.showFormatSelector ?? true,
                    copy: options?.showCopyAction ?? true,
                    swatches: offered.cast<int>(),
                  ),
                  enabled: scope.enabled,
                  readOnly: scope.readOnly,
                  statesController: states,
                  selectsAll: input.entry?.selectAllOnFocus ?? false,
                  look: style.look.copyWith(
                    hint: _entryPlaceholder(input.content, scope),
                    leading:
                        (input.content?.leading == null ||
                                input.content?.leading ==
                                    skir.InputAdornment.default_) &&
                            scope.associationFor(input.control).prefix?.node ==
                                null
                        ? null
                        : adornments.insideLeading,
                    trailing: adornments.insideTrailing,
                  ),
                  display: (value) =>
                      _mappedDisplay(
                        scope,
                        input.mappings,
                        value.asValue,
                        reference: input.control.binding,
                      ) ??
                      encode(value),
                  onChanged: (value) => write(value.asValue),
                  onCleared: () => write(skir.DataValue.unfilled),
                  onDone: complete,
                  popup: _pickerPopup(context, scope, input.popup),
                );
                return adornments.around(field);
              },
            ),
      ),
      labelsInput: true,
      beside: _wide(input.includeAlpha ? 216 : 196),
    );
  }
}

extension DataValueSwatch on skir.DataValue {
  /// The color this is, when [type] or the value itself says that it is one.
  Color? colorOf(skir.TypeUse? type) {
    final color = expressionColorUse.definition;
    return switch (this) {
      skir.DataValue_namedWrapper(:final value)
          when value.actualType.definition == color =>
        value.payload.asColorOrNull,
      skir.DataValue_integerWrapper() => switch (type.withoutNullableWrappers) {
        skir.TypeUse_namedWrapper(:final value)
            when value.definition == color =>
          asColorOrNull,
        _ => null,
      },
      _ => null,
    };
  }
}

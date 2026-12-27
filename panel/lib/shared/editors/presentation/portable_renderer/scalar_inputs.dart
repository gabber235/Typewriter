part of "../portable_presentation_renderer.dart";

extension _PortableScalarInputRendering on PortablePresentationNodeRenderer {
  Widget _renderEntry({
    required skir.BoundControl control,
    required PortablePresentationScope scope,
    required IconData nativeIcon,
    required FieldFormat<skir.DataValue> format,
    skir.InputAppearance? appearance,
    skir.InputContent? content,
    skir.ValueMappings? mappings,
    skir.TextEntryInteractionOptions? entry,
    Widget Function(
      BuildContext,
      void Function(skir.DataValue? Function(PortablePresentationScope)),
    )?
    trailingBuilder,
  }) {
    final current = scope.read(control.binding)?.authoredPayload;
    if (current == null) {
      return _diagnostic("The ${format.name} binding is unavailable");
    }
    return _controlFrame(
      control,
      appearance == null ? scope : scope.withAppearance(appearance),
      _PortableEntryEditing(
        key: ValueKey((
          node.nodeId,
          scope.nativeSourceIdentity(control.binding),
          scope.diagnosticTarget(control.binding),
        )),
        scope: scope,
        control: control,
        mappings: mappings,
        parse: format.read,
        validate: format.check,
        builder: (context, write, complete, mutate) =>
            _PortableControlInteraction(
              scope: scope,
              builder: (context, states, reportInvalid) {
                final style = _controlStyle(context, scope, appearance);
                final leadingNode = switch (content?.leading) {
                  skir.InputAdornment_contentWrapper(:final value) => value,
                  _ => scope.associationFor(control).prefix?.node,
                };
                final leading = _entryLeading(
                  context,
                  control,
                  content,
                  scope,
                  style,
                  nativeIcon,
                );
                final suffix = _entrySuffix(content, scope);
                final externalLeading = _interactiveAdornment(leadingNode);
                final externalSuffix = _interactiveAdornment(content?.suffix);
                final diagnostics = PortableControlDiagnostics.of(context);
                final outsideTrailing = <Widget>[
                  ?trailingBuilder?.call(context, mutate),
                  if (externalSuffix) ?suffix,
                ];
                return _entryComposition(
                  leading: externalLeading ? leading : null,
                  trailing: outsideTrailing.isEmpty
                      ? null
                      : Row(
                          mainAxisSize: MainAxisSize.min,
                          children: outsideTrailing,
                        ),
                  child: _semanticInput(
                    control,
                    scope,
                    ValidatedTextField<skir.DataValue>(
                      key: ValueKey("${node.nodeId}.input"),
                      value: current == skir.DataValue.unfilled
                          ? null
                          : current,
                      format: _SelectingFormat(
                        format,
                        selectsAll: entry?.selectAllOnFocus,
                      ),
                      enabled: scope.enabled,
                      readOnly: scope.readOnly,
                      statesController: states,
                      look: style.look.copyWith(
                        hint: _entryPlaceholder(content, scope) ?? format.hint,
                        help: current == skir.DataValue.unfilled
                            ? "This value is Unfilled"
                            : null,
                        leading: externalLeading ? null : leading,
                        trailing: [if (!externalSuffix) ?suffix],
                      ),
                      display: (value) =>
                          _mappedDisplay(
                            scope,
                            mappings,
                            value,
                            reference: control.binding,
                          ) ??
                          format.write(value),
                      onChanged: write,
                      events: FieldEvents(onCommitted: complete),
                      problems: ProblemReport(
                        identity: diagnostics.identity,
                        onChanged: (message) {
                          diagnostics.onValidationChanged(message);
                          reportInvalid(message);
                        },
                      ),
                    ),
                  ),
                );
              },
            ),
      ),
      labelsInput: true,
    );
  }

  Widget _renderTextInput(
    skir.TextControl input,
    PortablePresentationScope scope,
  ) {
    final current = scope.read(input.control.binding)?.authoredPayload;
    if (current != skir.DataValue.unfilled &&
        current is! skir.DataValue_stringValueWrapper) {
      return _diagnostic("The text control binding is unavailable");
    }
    return _controlFrame(
      input.control,
      input.appearance == null
          ? scope
          : scope.withAppearance(input.appearance!),
      _PortableEntryEditing(
        key: ValueKey((
          node.nodeId,
          scope.nativeSourceIdentity(input.control.binding),
          scope.diagnosticTarget(input.control.binding),
        )),
        scope: scope,
        control: input.control,
        mappings: input.mappings,
        parse: skir.DataValue.wrapStringValue,
        builder: (context, write, complete, mutate) =>
            _PortableControlInteraction(
              scope: scope,
              builder: (context, states, reportInvalid) {
                final style = _controlStyle(context, scope, input.appearance);
                final shown =
                    FormulaDisplayScope.maybeOf(context) ??
                    current?.authoredString ??
                    "";
                final options = input.options;
                final lines = switch (options.lines) {
                  skir.TextLines_multipleWrapper(:final value) => value,
                  _ => null,
                };
                final multiple = lines != null;
                final leadingNode = switch (input.content?.leading) {
                  skir.InputAdornment_contentWrapper(:final value) => value,
                  _ => scope.associationFor(input.control).prefix?.node,
                };
                final leading = _entryLeading(
                  context,
                  input.control,
                  input.content,
                  scope,
                  style,
                  Icons.edit_outlined,
                );
                final suffix = _entrySuffix(input.content, scope);
                final outsideLeading = _interactiveAdornment(leadingNode);
                final outsideSuffix = _interactiveAdornment(
                  input.content?.suffix,
                );
                return _entryComposition(
                  leading: outsideLeading ? leading : null,
                  trailing: outsideSuffix ? suffix : null,
                  child: FormulaCompletionField(
                    text: shown,
                    builder: (completion) => _semanticInput(
                      input.control,
                      scope,
                      EditorTextField(
                        key: ValueKey("${node.nodeId}.input"),
                        controller: completion?.controller,
                        inputFieldController: completion?.inputFieldController,
                        keys: FieldKeys(
                          typing: completion?.actions ?? const [],
                        ),
                        text: shown,
                        displayText: current == null
                            ? null
                            : _mappedDisplay(
                                scope,
                                input.mappings,
                                current,
                                reference: input.control.binding,
                              ),
                        readOnly: scope.readOnly,
                        enabled: scope.enabled,
                        statesController: states,
                        entry: TextEntry(
                          selectsAll: input.entry?.selectAllOnFocus ?? false,
                          minLines: lines?.minimum ?? (multiple ? 3 : 1),
                          maxLines: multiple ? lines.maximum : 1,
                          keyboard: switch (options.purpose) {
                            skir.TextPurpose.email =>
                              TextInputType.emailAddress,
                            skir.TextPurpose.url => TextInputType.url,
                            _ =>
                              multiple
                                  ? TextInputType.multiline
                                  : TextInputType.text,
                          },
                          hidden: options.purpose == skir.TextPurpose.password,
                          capitalization: switch (options.capitalization) {
                            skir.TextCapitalization.words =>
                              TextCapitalization.words,
                            skir.TextCapitalization.sentences =>
                              TextCapitalization.sentences,
                            skir.TextCapitalization.characters =>
                              TextCapitalization.characters,
                            _ => TextCapitalization.none,
                          },
                          suggestions:
                              options.suggestions ??
                              options.purpose != skir.TextPurpose.password,
                          limit: options.length?.maximumGraphemes,
                          limitEnforcement: options.length == null
                              ? null
                              : options.length!.enforceAfterComposition
                              ? MaxLengthEnforcement
                                    .truncateAfterCompositionEnds
                              : MaxLengthEnforcement.enforced,
                          formatters: [
                            for (final filter in options.characterFilters)
                              switch (filter) {
                                skir.CharacterFilter_allowWrapper(
                                  :final value,
                                ) =>
                                  FilteringTextInputFormatter.allow(
                                    RegExp(value),
                                  ),
                                skir.CharacterFilter_denyWrapper(
                                  :final value,
                                ) =>
                                  FilteringTextInputFormatter.deny(
                                    RegExp(value),
                                  ),
                                _ => throw const FormatException(
                                  "The text filter is unavailable",
                                ),
                              },
                          ],
                        ),
                        look: style.look.copyWith(
                          hint:
                              _entryPlaceholder(input.content, scope) ??
                              "Enter text",
                          leading: outsideLeading ? null : leading,
                          trailing: [if (!outsideSuffix) ?suffix],
                        ),
                        onChanged: (text) {
                          write(skir.DataValue.wrapStringValue(text));
                          completion?.typed();
                        },
                        events: FieldEvents(onCommitted: complete),
                      ),
                    ),
                  ),
                );
              },
            ),
      ),
      labelsInput: true,
    );
  }

  Widget _renderNumericInput(
    skir.NumericControl input,
    PortablePresentationScope scope,
  ) {
    final current = scope.read(input.control.binding)?.authoredPayload;
    final expected = scope.expectedPayloadType(input.control.binding);
    if (current == null ||
        portableNumericInputText(current: current, expected: expected) ==
            null) {
      return _diagnostic("The numeric binding is unavailable");
    }
    final localeExpression = input.options.editingLocale;
    final locale = localeExpression == null
        ? null
        : switch (_string(scope, localeExpression)) {
            _ResolvedValue(:final value) => value,
            _ResolvedFailure(:final message) => throw PresentationValueFailure(
              message,
            ),
          };
    if (locale != null &&
        Intl.verifiedLocale(
              locale,
              NumberFormat.localeExists,
              onFailure: (_) => null,
            ) ==
            null) {
      throw const PresentationValueFailure(
        "The numeric editing locale is unavailable",
      );
    }
    final symbols = locale == null
        ? null
        : NumberFormat.decimalPattern(locale).symbols;
    String normalize(String text) {
      if (symbols == null) return text;
      final zero = symbols.ZERO_DIGIT.runes.single;
      final digits = String.fromCharCodes(
        text.runes.map(
          (rune) => rune >= zero && rune < zero + 10 ? rune - zero + 48 : rune,
        ),
      );
      return digits
          .replaceAll(symbols.GROUP_SEP, "")
          .replaceAll(symbols.DECIMAL_SEP, ".")
          .replaceAll(symbols.MINUS_SIGN, "-");
    }

    skir.DataValue parse(String text) {
      final normalized = normalize(text);
      if (normalized.isEmpty) return skir.DataValue.unfilled;
      return admitPortableNumericInput(
            current: current,
            expected: expected,
            text: normalized,
          ) ??
          (throw const FormatException("Enter a valid number"));
    }

    skir.DataValue? option(
      skir.ExpressionNode? expression, [
      PortablePresentationScope? evaluation,
    ]) {
      if (expression == null) return null;
      return switch ((evaluation ?? scope).evaluate(expression)) {
        PortableExpressionAvailable(:final value)
            when value is skir.DataValue_integerWrapper ||
                value is skir.DataValue_floatWrapper ||
                value is skir.DataValue_decimalWrapper =>
          value,
        _ => throw const PresentationValueFailure(
          "Numeric options must produce an available numeric value",
        ),
      };
    }

    final minimum = option(input.options.minimum);
    final maximum = option(input.options.maximum);
    final configuredStep = option(input.options.step);
    if (minimum != null &&
        maximum != null &&
        (comparePortableNumericValues(minimum, maximum) ?? 1) > 0) {
      return _diagnostic("Numeric minimum exceeds maximum");
    }
    if (configuredStep != null &&
        (comparePortableNumericValues(
                  configuredStep,
                  skir.DataValue.wrapInteger("0"),
                ) ??
                0) <=
            0) {
      return _diagnostic("The numeric step must be positive");
    }
    return _renderEntry(
      control: input.control,
      scope: scope,
      nativeIcon: Icons.numbers,
      appearance: input.appearance,
      content: input.content,
      mappings: input.mappings,
      entry: input.entry,
      format: FieldFormat.by(
        name: "number",
        write: (value) =>
            (portableNumericInputText(current: value, expected: expected) ?? "")
                .replaceAll(".", symbols?.DECIMAL_SEP ?? "."),
        read: parse,
        entry: const TextEntry(
          keyboard: TextInputType.numberWithOptions(
            signed: true,
            decimal: true,
          ),
        ),
        check: (value) {
          if (minimum != null &&
              (comparePortableNumericValues(value, minimum) ?? 0) < 0) {
            return "The number is below the minimum";
          }
          if (maximum != null &&
              (comparePortableNumericValues(value, maximum) ?? 0) > 0) {
            return "The number exceeds the maximum";
          }
          return null;
        },
      ),
      trailingBuilder: input.options.steppers == skir.NumericSteppers.inline
          ? (context, mutate) => Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final direction in [-1, 1])
                  Button.icon(
                    label: direction < 0 ? "Decrease" : "Increase",
                    icon: Icon(direction < 0 ? Icons.remove : Icons.add),
                    onPressed: scope.enabled && !scope.readOnly
                        ? () => mutate((fresh) {
                            final value = fresh
                                .read(input.control.binding)
                                ?.authoredPayload;
                            if (value == null) return null;
                            final step = input.options.step == null
                                ? switch (value) {
                                    skir.DataValue_floatWrapper() =>
                                      skir.DataValue.wrapFloat(1),
                                    skir.DataValue_decimalWrapper() =>
                                      skir.DataValue.wrapDecimal("1"),
                                    _ => skir.DataValue.wrapInteger("1"),
                                  }
                                : switch (fresh.evaluate(input.options.step!)) {
                                    PortableExpressionAvailable(:final value) =>
                                      value,
                                    _ => null,
                                  };
                            if (step == null ||
                                (comparePortableNumericValues(
                                          step,
                                          skir.DataValue.wrapInteger("0"),
                                        ) ??
                                        0) <=
                                    0) {
                              return null;
                            }
                            final minimum = option(
                              input.options.minimum,
                              fresh,
                            );
                            final maximum = option(
                              input.options.maximum,
                              fresh,
                            );
                            final replacement = stepPortableNumericValue(
                              current: value,
                              step: step,
                              expected: expected,
                              direction: direction,
                            );
                            if (replacement == null ||
                                minimum != null &&
                                    (comparePortableNumericValues(
                                              replacement,
                                              minimum,
                                            ) ??
                                            -1) <
                                        0 ||
                                maximum != null &&
                                    (comparePortableNumericValues(
                                              replacement,
                                              maximum,
                                            ) ??
                                            1) >
                                        0) {
                              return null;
                            }
                            return replacement;
                          })
                        : null,
                  ),
              ],
            )
          : null,
    );
  }

  Widget _renderBytesInput(
    skir.BytesControl input,
    PortablePresentationScope scope,
  ) {
    final options = input.options;
    final isBase64 =
        options?.editingEncoding == skir.BytesEditingEncoding.base64;
    final groupSize = options?.groupSize;
    if (groupSize != null && groupSize <= 0) {
      return _diagnostic("Byte grouping must be positive");
    }
    String encode(skir.DataValue value) {
      if (value is! skir.DataValue_bytesWrapper) return "";
      final encoded = isBase64
          ? value.value.toBase64()
          : value.value.toBase16();
      if (groupSize == null) return encoded;
      final width = isBase64 ? groupSize : groupSize * 2;
      return [
        for (var offset = 0; offset < encoded.length; offset += width)
          encoded.substring(offset, (offset + width).clamp(0, encoded.length)),
      ].join(" ");
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _renderEntry(
          control: input.control,
          scope: scope,
          nativeIcon: Icons.data_object,
          appearance: input.appearance,
          content: input.content,
          mappings: input.mappings,
          entry: input.entry,
          format: FieldFormat.by(
            name: "bytes",
            write: encode,
            read: (text) {
              final raw = text.replaceAll(RegExp(r"\s"), "");
              if (raw.isEmpty) return skir.DataValue.unfilled;
              try {
                return skir.DataValue.wrapBytes(
                  isBase64
                      ? skir.ByteString.fromBase64(raw)
                      : skir.ByteString.fromBase16(raw),
                );
              } on Object {
                throw FormatException(
                  isBase64
                      ? "Enter valid Base64 bytes"
                      : "Enter complete hexadecimal bytes",
                );
              }
            },
          ),
        ),
        if (options?.showCount == true)
          Text(switch (scope.read(input.control.binding)?.authoredPayload) {
            skir.DataValue_bytesWrapper(:final value) =>
              "${value.length} bytes",
            _ => "No byte value",
          }),
        if (scope.read(input.control.binding)?.authoredPayload ==
            skir.DataValue.unfilled)
          Button(
            label: "Use empty bytes",
            strength: ButtonStrength.plain,
            onPressed: scope.enabled && !scope.readOnly
                ? () => scope.writePayload(
                    input.control.binding,
                    skir.DataValue.wrapBytes(skir.ByteString.empty),
                  )
                : null,
          ),
      ],
    );
  }
}

/// [format], selecting the text on the way in where a creator said so.
class _SelectingFormat extends FieldFormat<skir.DataValue> {
  const _SelectingFormat(this.format, {required this.selectsAll});

  final FieldFormat<skir.DataValue> format;
  final bool? selectsAll;

  @override
  String get name => format.name;

  @override
  String get hint => format.hint;

  @override
  TextEntry get entry => format.entry.selecting(selectsAll: selectsAll);

  @override
  bool get steps => format.steps;

  @override
  String write(skir.DataValue value) => format.write(value);

  @override
  skir.DataValue read(String text) => format.read(text);

  @override
  String? check(skir.DataValue value) => format.check(value);

  @override
  String? explain(skir.DataValue value) => format.explain(value);

  @override
  TextEditingValue? step(TextEditingValue text, int by) =>
      format.step(text, by);
}

part of "../portable_presentation_renderer.dart";

/// Date time and duration controls.
extension _PortableTemporalInputRendering on PortablePresentationNodeRenderer {
  Widget _renderDateTimeInput(
    BuildContext context,
    skir.DateTimeControl input,
    PortablePresentationScope scope,
  ) {
    final payload = scope.read(input.control.binding)?.authoredPayload;
    final timestamp = payload is skir.DataValue_timestampWrapper
        ? payload.value
        : null;
    if (payload == null ||
        timestamp == null && payload != skir.DataValue.unfilled) {
      return _diagnostic("The date and time binding is unavailable");
    }
    final date = input.includeDate != false;
    final time = input.includeTime != false;
    if (!date && !time) {
      return _diagnostic("Enable at least one date and time component");
    }
    DateTime? bound(skir.ExpressionNode? expression) => expression == null
        ? null
        : switch (scope.evaluate(expression)) {
            PortableExpressionAvailable(
              value: skir.DataValue_timestampWrapper(:final value),
            ) =>
              value,
            _ => throw const FormatException(
              "Date bounds must produce a timestamp",
            ),
          };
    final minimum = bound(input.options?.minimum);
    final maximum = bound(input.options?.maximum);
    final increment = _durationMilliseconds(
      scope,
      input.options?.timeIncrement,
    );
    if (increment != null && (!time || increment <= 0)) {
      return _diagnostic(
        "The time increment needs a time component and a positive duration",
      );
    }
    String encode(DateTime value) =>
        value.toEditorText(includeDate: date, includeTime: time);
    String? validate(skir.DataValue value) {
      if (value is! skir.DataValue_timestampWrapper) return null;
      if (minimum != null && value.value.isBefore(minimum)) {
        return "The timestamp is below the minimum";
      }
      if (maximum != null && value.value.isAfter(maximum)) {
        return "The timestamp exceeds the maximum";
      }
      return null;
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
        parse: (text) => text.isEmpty
            ? skir.DataValue.unfilled
            : skir.DataValue.wrapTimestamp(
                text.parseEditorDateTime(
                  current: timestamp ?? DateTime.now().toUtc(),
                  includeDate: date,
                  includeTime: time,
                ),
              ),
        validate: validate,
        builder: (context, write, complete, mutate) =>
            _PortableControlInteraction(
              scope: scope,
              builder: (context, states, reportInvalid) {
                final style = _controlStyle(context, scope, input.appearance);
                final popup = input.popup;
                final constraints = _popupConstraints(scope, popup);
                final leading = _entryLeading(
                  context,
                  input.control,
                  input.content,
                  scope,
                  style,
                  date ? Icons.calendar_month : Icons.schedule,
                );
                final leadingNode = switch (input.content?.leading) {
                  skir.InputAdornment_contentWrapper(:final value) => value,
                  _ => scope.associationFor(input.control).prefix?.node,
                };
                final externalLeading = _interactiveAdornment(leadingNode);
                final suffix = _entrySuffix(input.content, scope);
                final externalSuffix = _interactiveAdornment(
                  input.content?.suffix,
                );
                final field = DateTimePickerField(
                  showDefaultIcon: false,
                  key: ValueKey("${node.nodeId}.input"),
                  value: timestamp,
                  includeDate: date,
                  includeTime: time,
                  minimum: minimum,
                  maximum: maximum,
                  timeIncrementMilliseconds: increment,
                  showPicker:
                      input.options?.presentation !=
                      skir.DateTimePickerPresentation.text,
                  enabled: scope.enabled,
                  readOnly: scope.readOnly,
                  statesController: states,
                  selectAllOnFocus: input.entry?.selectAllOnFocus,
                  look: style.look.copyWith(
                    hint: _entryPlaceholder(input.content, scope),
                    leading: externalLeading ? null : leading,
                    trailing: [if (!externalSuffix) ?suffix],
                  ),
                  display: (value) =>
                      _mappedDisplay(
                        scope,
                        input.mappings,
                        skir.DataValue.wrapTimestamp(value),
                        reference: input.control.binding,
                      ) ??
                      encode(value),
                  validator: (value) =>
                      validate(skir.DataValue.wrapTimestamp(value)),
                  onChanged: (value) {
                    final replacement = skir.DataValue.wrapTimestamp(
                      value.toUtc(),
                    );
                    if (validate(replacement) == null) write(replacement);
                  },
                  onCleared: () => write(skir.DataValue.unfilled),
                  onCommittedDone: complete,
                  onPickerCommitted: (value) =>
                      complete(TextEditingValue(text: encode(value))),
                  popupPadding: popup?.padding == null
                      ? null
                      : _presentationInsets(popup!.padding),
                  popupColor: popup?.fill == null
                      ? null
                      : PresentationValueEnvironment.of(context)
                            .resolve(popup!.fill!, scope),
                  popupShape: _popupShape(context, scope, popup),
                  popupConstraints: constraints,
                  overlayConfig: constraints == null
                      ? null
                      : AnchoredOverlayConfig(
                          preferredSide: AnchoredOverlaySide.bottom,
                          spacing: 6,
                          sharedAxisConstraintMode:
                              SharedAxisConstraintMode.none,
                          maxWidth: constraints.maxWidth.isFinite
                              ? constraints.maxWidth
                              : constraints.constrainWidth(372),
                          maxHeight: constraints.maxHeight.isFinite
                              ? constraints.maxHeight
                              : 610,
                        ),
                );
                return _entryComposition(
                  child: field,
                  leading: externalLeading ? leading : null,
                  trailing: externalSuffix ? suffix : null,
                );
              },
            ),
      ),
    );
  }

  Widget _renderDurationInput(
    skir.DurationControl input,
    PortablePresentationScope scope,
  ) {
    final options = input.options;
    final minimum = _durationMilliseconds(scope, options?.minimum);
    final maximum = _durationMilliseconds(scope, options?.maximum);
    final step = _durationMilliseconds(scope, options?.step);
    if (minimum != null && maximum != null && minimum > maximum ||
        step != null && step <= 0) {
      return _diagnostic(
        "Duration bounds must be ordered and its step must be positive",
      );
    }
    return _renderEntry(
      control: input.control,
      scope: scope,
      nativeIcon: Icons.timer,
      format: _AuthoredDuration(
        DurationFormat(
          minimum: minimum == null ? null : Duration(milliseconds: minimum),
          maximum: maximum == null ? null : Duration(milliseconds: maximum),
        ),
      ),
      appearance: input.appearance,
      content: input.content,
      mappings: input.mappings,
      entry: input.entry,
      trailingBuilder: options?.step == null
          ? null
          : (context, mutate) => Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final direction in [-1, 1])
                  Button.icon(
                    label: direction < 0
                        ? "Decrease duration"
                        : "Increase duration",
                    icon: Icon(direction < 0 ? Icons.remove : Icons.add),
                    onPressed: scope.enabled && !scope.readOnly
                        ? () => mutate((fresh) {
                            final value = fresh
                                .read(input.control.binding)
                                ?.authoredPayload;
                            final step = _durationMilliseconds(
                              fresh,
                              options!.step,
                            );
                            if (value is! skir.DataValue_durationWrapper ||
                                step == null ||
                                step <= 0) {
                              return null;
                            }
                            final nextMilliseconds =
                                BigInt.from(value.value.value.milliseconds) +
                                BigInt.from(direction) * BigInt.from(step);
                            final limit = BigInt.from(
                              PortableDurationMilliseconds.maximum,
                            );
                            if (nextMilliseconds < -limit ||
                                nextMilliseconds > limit) {
                              return null;
                            }
                            final next = nextMilliseconds.toInt();
                            final minimum = _durationMilliseconds(
                              fresh,
                              options.minimum,
                            );
                            final maximum = _durationMilliseconds(
                              fresh,
                              options.maximum,
                            );
                            if (minimum != null && next < minimum ||
                                maximum != null && next > maximum) {
                              return null;
                            }
                            return skir.DataValue.createDuration(
                              value: skir.Duration(milliseconds: next),
                            );
                          })
                        : null,
                  ),
              ],
            ),
    );
  }

  int? _durationMilliseconds(
    PortablePresentationScope scope,
    skir.ExpressionNode? expression,
  ) {
    if (expression == null) return null;
    final milliseconds = switch (scope.evaluate(expression)) {
      PortableExpressionAvailable(
        value: skir.DataValue_durationWrapper(:final value),
      ) =>
        value.value.milliseconds,
      _ => throw const FormatException(
        "The duration option must produce a duration",
      ),
    };
    if (!milliseconds.isPortableDurationMilliseconds) {
      throw const FormatException("Duration exceeds the supported range");
    }
    return milliseconds;
  }
}

/// Writes an authored duration like every other duration of the panel. Nothing
/// typed leaves it unfilled.
class _AuthoredDuration extends FieldFormat<skir.DataValue> {
  const _AuthoredDuration(this.format);

  final DurationFormat format;

  static Duration? _of(skir.DataValue value) =>
      value is skir.DataValue_durationWrapper
      ? Duration(milliseconds: value.value.value.milliseconds)
      : null;

  @override
  String get name => format.name;

  @override
  String get hint => format.hint;

  @override
  bool get steps => true;

  @override
  String write(skir.DataValue value) => value is skir.DataValue_durationWrapper
      ? value.value.value.milliseconds.durationText
      : "";

  @override
  skir.DataValue read(String text) {
    if (text.trim().isEmpty) return skir.DataValue.unfilled;
    final milliseconds = text.durationMilliseconds;
    if (!milliseconds.isPortableDurationMilliseconds) {
      throw const FormatException("Duration exceeds the supported range");
    }
    return skir.DataValue.createDuration(
      value: skir.Duration(milliseconds: milliseconds),
    );
  }

  @override
  String? check(skir.DataValue value) => switch (_of(value)) {
    null => null,
    final duration => format.check(duration),
  };

  @override
  String? explain(skir.DataValue value) => switch (_of(value)) {
    null => null,
    final duration => format.explain(duration),
  };

  @override
  TextEditingValue? step(TextEditingValue text, int by) =>
      format.step(text, by);
}

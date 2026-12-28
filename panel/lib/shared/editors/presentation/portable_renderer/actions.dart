part of "../portable_presentation_renderer.dart";

extension _PortableScopeActions on PortablePresentationScope {
  /// What [editorAction] runs as now. Two controls that would send the same
  /// event share one operation.
  PortableOperationKey operationKeyOf(skir.EditorAction editorAction) {
    final event = switch (editorAction) {
      skir.EditorAction_emitWrapper(:final value) => value.read(evaluate),
      _ => null,
    };
    return event is PortableEventReady
        ? PortableOperationKey.emit(event.event)
        : PortableOperationKey.execute(sourceAction(editorAction));
  }

  Future<void> executeAction(
    skir.EditorAction editorAction, {
    VoidCallback? onApplied,
  }) async {
    final target = host;
    if (!canExecuteActionFor(editorAction) || target == null) return;
    final context = invocation;
    final key = operationKeyOf(editorAction);
    // A second press while the same event is on its way asks for the same
    // thing, so it waits for the first instead of acting twice.
    if (editorAction is skir.EditorAction_emitWrapper &&
        operations.isPending(key)) {
      return;
    }
    await operations.run(
      key: key,
      onApplied: onApplied,
      operation: () async {
        if (editorAction
            case skir.EditorAction_localWrapper(
              value: skir.LocalEditorAction_setValueWrapper(:final value),
            )
            when projectedWriters.containsKey(value.target.bindingId)) {
          final evaluated = evaluate(value.value);
          if (evaluated case PortableExpressionAvailable(
            value: final replacement,
          )) {
            return apply(value.target, replacement, reads: evaluated.reads);
          }
          return PortablePresentationWriteRejected([
            PortablePresentationDiagnostic(
              code: "action_value_unavailable",
              message: switch (evaluated) {
                PortableExpressionFailed(:final message) => message,
                _ => "The action value is unavailable",
              },
              severity: skir.DiagnosticSeverity.error,
              targets: [diagnosticTarget(value.target)],
            ),
          ]);
        }
        return target.execute(editorAction, context: context);
      },
    );
  }

  void moveListItem(
    skir.BindingRef target,
    skir.ItemId item,
    skir.ItemId? after,
  ) => unawaited(
    executeAction(
      skir.EditorAction.wrapLocal(
        skir.LocalEditorAction.createMoveListItem(
          target: target,
          item: item,
          after: after,
        ),
      ),
    ),
  );

  Future<void> addCollectionItem(skir.BindingRef reference) async {
    final target = host;
    if (!canExecuteAction || target is! PortableCollectionMutationHost) return;
    final address = diagnosticTarget(reference);
    final context = invocation;
    await operations.run(
      key: PortableOperationKey.addItem(address),
      input: PortableDiagnosticObservation(
        target: address,
        value: read(reference),
      ),
      operation: () => (target! as PortableCollectionMutationHost)
          .addCollectionItem(reference, context: context),
    );
  }

  void addMapRow(skir.BindingRef reference) {
    final target = host;
    if (!canExecuteAction || target is! PortableCollectionMutationHost) return;
    final address = diagnosticTarget(reference);
    final context = invocation;
    unawaited(
      operations.run(
        key: PortableOperationKey.addMapRow(address),
        input: PortableDiagnosticObservation(
          target: address,
          value: read(reference),
        ),
        operation: () => (target! as PortableCollectionMutationHost).addMapRow(
          reference,
          context: context,
        ),
      ),
    );
  }
}

extension _PortableActionRendering on PortablePresentationNodeRenderer {
  Widget _renderCommitControls(
    skir.CommitControlsElement element,
    PortablePresentationScope childScope,
  ) {
    final reference = childScope.sourceReference(element.binding);
    if (reference == null || !childScope.enabled || childScope.readOnly) {
      return const SizedBox.shrink();
    }
    final control = childScope.host?.commitControl(
      reference,
      context: childScope.invocation,
    );
    return control == null
        ? const SizedBox.shrink()
        : ApplyControls(control: control);
  }

  Widget _renderButton(
    skir.ButtonElement button,
    PortablePresentationScope childScope,
  ) => _actionAppearance(
    childScope,
    button.appearance,
    (context, look) => Button(
      label: _actionText(childScope, button.label)!,
      tooltip: look.tooltip,
      icon: button.icon == null
          ? null
          : PortablePresentationNodeRenderer(
              node: button.icon!,
              scope: childScope,
            ),
      strength: look.strength ?? ButtonStrength.solid,
      size: look.size,
      color: look.color,
      states: look.states,
      onPressed: childScope.canExecuteActionFor(button.action)
          ? () => childScope.executeAction(button.action)
          : null,
    ),
    action: button.action,
  );

  Widget _renderSecondaryAction(
    skir.SecondaryAction secondary,
    PortablePresentationScope childScope,
  ) => KeyedSubtree(
    key: ValueKey(secondary.actionId),
    child: _renderIconButton(
      skir.IconButtonElement(
        icon: secondary.icon,
        semanticLabel: secondary.label,
        action: secondary.action,
        appearance: null,
      ),
      childScope,
    ),
  );

  Widget _renderIconButton(
    skir.IconButtonElement button,
    PortablePresentationScope childScope,
  ) => _actionAppearance(childScope, button.appearance, (context, look) {
    final icon = _actionText(childScope, button.icon)!;
    final name = _actionText(childScope, button.semanticLabel)!;
    final reason = childScope.unavailableReasonOf(button.action);
    return Button.icon(
      label: reason == null ? name : "$name. $reason",
      tooltip: look.tooltip,
      icon: Icones(icon),
      strength: look.strength ?? ButtonStrength.plain,
      size: look.size,
      color: look.color,
      states: look.states,
      onPressed: childScope.canExecuteActionFor(button.action)
          ? () => childScope.executeAction(button.action)
          : null,
    );
  }, enabled: childScope.canExecuteActionFor(button.action));

  Widget _renderMenu(
    skir.MenuElement menu,
    PortablePresentationScope childScope,
  ) => _actionAppearance(childScope, menu.appearance, (context, look) {
    if (menu.items.where((item) => !item.separator).isEmpty) {
      return _diagnostic("The menu has no available actions");
    }
    final label = _actionText(childScope, menu.label) ?? "Open menu";
    final popup = menu.popup;
    final constraints = _popupConstraints(childScope, popup);
    final shape = _popupShape(context, childScope, popup);
    return MenuAnchor(
      animated: true,
      style: MenuStyle(
        minimumSize: constraints == null
            ? null
            : WidgetStatePropertyAll(
                Size(constraints.minWidth, constraints.minHeight),
              ),
        maximumSize: constraints == null
            ? null
            : WidgetStatePropertyAll(
                Size(constraints.maxWidth, constraints.maxHeight),
              ),
        padding: popup?.padding == null
            ? null
            : WidgetStatePropertyAll(_presentationInsets(popup!.padding)),
        backgroundColor: popup?.fill == null
            ? null
            : WidgetStatePropertyAll(_color(context, childScope, popup!.fill)),
        shape: shape == null ? null : WidgetStatePropertyAll(shape),
      ),
      menuChildren: [
        for (final item in menu.items)
          if (item.separator)
            const Divider()
          else
            _EventAvailability(
              actions: [?item.action],
              scope: childScope,
              builder: item.renderConfigured,
            ),
      ],
      builder: (context, controller, child) {
        void toggle() =>
            controller.isOpen ? controller.close() : controller.open();
        final strength = look.strength;
        final onPressed = childScope.canExecuteAction ? toggle : null;
        if (strength == null) {
          return Button.icon(
            label: label,
            tooltip: look.tooltip,
            icon: const Icones("material-symbols:more-vert"),
            size: look.size,
            color: look.color,
            states: look.states,
            onPressed: onPressed,
          );
        }
        return Button(
          label: label,
          tooltip: look.tooltip,
          trailing: const Icon(Icons.arrow_drop_down),
          strength: strength,
          size: look.size,
          color: look.color,
          states: look.states,
          onPressed: onPressed,
        );
      },
    );
  });
}

String? _actionText(
  PortablePresentationScope scope,
  skir.ExpressionNode? node,
) => node == null
    ? null
    : switch (_string(scope, node)) {
        _ResolvedValue(:final value) => value,
        _ResolvedFailure(:final message) => throw PresentationValueFailure(
          message,
        ),
      };

/// What an author chooses about a button. The rest of its look is the panel's,
/// so every button feels the same.
typedef _ActionLook = ({
  ButtonStrength? strength,
  ButtonSize size,
  Color? color,
  String? tooltip,
  WidgetStatesController states,
});

Widget _actionAppearance(
  PortablePresentationScope scope,
  skir.ActionAppearance? appearance,
  Widget Function(BuildContext context, _ActionLook look) builder, {
  bool? enabled,

  /// The action the control runs. It decides whether the control is enabled
  /// and gives its reason as the tooltip when it is not.
  skir.EditorAction? action,
}) => HookBuilder(
  builder: (context) {
    final states = useWidgetStatesController();
    final observation = useWidgetStateObservation(states);
    return ValueListenableBuilder<Set<WidgetState>>(
      valueListenable: observation,
      builder: (context, values, child) => PresentationInteractionScope(
        value: PresentationInteraction.fromWidgetStates(values).copyWith(
          disabled:
              values.contains(WidgetState.disabled) ||
              !(enabled ??
                  (action == null
                      ? scope.canExecuteAction
                      : scope.canExecuteActionFor(action))),
          readOnly: scope.readOnly,
        ),
        child: Builder(
          builder: (context) {
            try {
              final input = appearance?.appearance;
              final color =
                  input?.fill ?? input?.valueStyle?.color ?? input?.iconColor;
              return builder(context, (
                strength: switch (appearance?.variant) {
                  skir.ButtonVariant.filled => ButtonStrength.solid,
                  skir.ButtonVariant.outlined => ButtonStrength.soft,
                  skir.ButtonVariant.text => ButtonStrength.plain,
                  _ => null,
                },
                size: _controlStyle(context, scope, input).dense ?? false
                    ? ButtonSize.small
                    : ButtonSize.medium,
                color: color == null ? null : _color(context, scope, color),
                tooltip:
                    (action == null
                        ? null
                        : scope.unavailableReasonOf(action)) ??
                    _actionText(scope, appearance?.tooltip),
                states: states,
              ));
            } on PresentationValueFailure catch (failure) {
              return _diagnostic(failure.message);
            }
          },
        ),
      ),
    );
  },
);

BoxConstraints? _popupConstraints(
  PortablePresentationScope scope,
  skir.PopupAppearance? popup,
) {
  if (popup == null) return null;
  double? dimension(skir.ExpressionNode? value) {
    if (value == null) return null;
    final number = _number(scope, value);
    if (number == null || !number.isFinite || number < 0) {
      throw const PresentationValueFailure(
        "Popup dimensions must be finite and nonnegative",
      );
    }
    return number;
  }

  final minimum = dimension(popup.minimumWidth) ?? 0;
  final maximum = dimension(popup.maximumWidth) ?? double.infinity;
  final extent = dimension(popup.maximumExtent) ?? double.infinity;
  if (minimum > maximum) {
    throw const PresentationValueFailure(
      "Popup minimum width exceeds its maximum width",
    );
  }
  return BoxConstraints(
    minWidth: minimum,
    maxWidth: maximum,
    maxHeight: extent,
  );
}

PickerPopup _pickerPopup(
  BuildContext context,
  PortablePresentationScope scope,
  skir.PopupAppearance? popup,
) => PickerPopup(
  padding: popup?.padding == null ? null : _presentationInsets(popup!.padding),
  color: popup?.fill == null
      ? null
      : PresentationValueEnvironment.of(context).resolve(popup!.fill!, scope),
  shape: _popupShape(context, scope, popup),
  constraints: _popupConstraints(scope, popup),
);

OutlinedBorder? _popupShape(
  BuildContext context,
  PortablePresentationScope scope,
  skir.PopupAppearance? popup,
) {
  if (popup == null || (popup.border == null && popup.radius == null)) {
    return null;
  }
  final border = popup.border;
  if (border != null && border is! skir.PresentationBorder_allWrapper) {
    throw const PresentationValueFailure(
      "Popup borders must use one uniform side",
    );
  }
  return RoundedRectangleBorder(
    side: border == null
        ? BorderSide.none
        : _borderSide(
            context,
            (border as skir.PresentationBorder_allWrapper).value,
            scope,
          ),
    borderRadius: popup.radius == null
        ? BorderRadius.zero
        : _radius(context, popup.radius!, scope) ?? BorderRadius.zero,
  );
}

extension _ConfiguredMenuItemRendering on skir.MenuItem {
  Widget renderConfigured(PortablePresentationScope scope) => HookBuilder(
    builder: (context) {
      final states = useWidgetStatesController();
      final observation = useWidgetStateObservation(states);
      return ValueListenableBuilder<Set<WidgetState>>(
        valueListenable: observation,
        builder: (context, observed, child) => PresentationInteractionScope(
          value: PresentationInteraction.fromWidgetStates(observed)
              .copyWith(readOnly: scope.readOnly),
          child: Builder(
            builder: (context) {
              try {
                final callback = action;
                if (callback == null) {
                  return _diagnostic("A menu action is missing");
                }
                final itemLabel = _actionText(scope, label)!;
                final detail = _actionText(scope, description);
                final unavailable = scope.unavailableReasonOf(callback);
                final reason =
                    unavailable ?? _actionText(scope, disabledReason);
                final condition = _boolean(scope, enabledIf, fallback: true);
                if (condition case _ResolvedFailure(:final message)) {
                  return _diagnostic(message);
                }
                final enabled =
                    scope.canExecuteActionFor(callback) &&
                    (condition as _ResolvedValue<bool>).value;
                return MenuItemButton(
                  statesController: states,
                  leadingIcon: icon == null
                      ? null
                      : PortablePresentationNodeRenderer(
                          node: icon!,
                          scope: scope,
                        ),
                  onPressed: enabled
                      ? () => unawaited(scope.executeAction(callback))
                      : null,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(itemLabel),
                      if (detail != null) Text(detail),
                      if (!enabled && reason != null) Text(reason),
                    ],
                  ),
                );
              } on PresentationValueFailure catch (failure) {
                return _diagnostic(failure.message);
              }
            },
          ),
        ),
      );
    },
  );
}

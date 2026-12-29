part of "../portable_presentation_renderer.dart";

/// Keeps authored actions in their lexical scope while merging only proven
/// collection command equivalents. Disclosure retains the body and excludes
/// collapsed focus. Removal focus is captured before a menu or confirmation
/// opens, so closing it cannot invent a new recovery origin.
final class _AuthoredPresentationHeader extends StatelessWidget {
  const _AuthoredPresentationHeader({
    required this.header,
    required this.body,
    required this.scope,
    this.contained = false,
    this.collectionControls = const [],
    this.collectionRecoveryFocusNode,
    this.collectionDisclosureFocusNode,
  });
  final skir.PresentationHeader header;
  final Widget body;
  final PortablePresentationScope scope;
  final bool contained;
  final List<_SuppliedHeaderControl> collectionControls;
  final FocusNode? collectionRecoveryFocusNode;
  final FocusNode? collectionDisclosureFocusNode;

  @override
  Widget build(BuildContext context) => _EventAvailability(
    actions: [
      for (final item in header.items)
        switch (item) {
          skir.HeaderItem_buttonWrapper(:final value) => value.action,
          skir.HeaderItem_booleanToggleWrapper(:final value) => value.action,
          _ => null,
        },
    ].nonNulls,
    scope: scope,
    builder: (scope) => _AuthoredPresentationHeaderContent(
      header: header,
      body: body,
      scope: scope,
      contained: contained,
      collectionControls: collectionControls,
      collectionRecoveryFocusNode: collectionRecoveryFocusNode,
      collectionDisclosureFocusNode: collectionDisclosureFocusNode,
    ),
  );
}

final class _AuthoredPresentationHeaderContent extends HookWidget {
  const _AuthoredPresentationHeaderContent({
    required this.header,
    required this.body,
    required this.scope,
    required this.contained,
    required this.collectionControls,
    required this.collectionRecoveryFocusNode,
    required this.collectionDisclosureFocusNode,
  });
  final skir.PresentationHeader header;
  final Widget body;
  final PortablePresentationScope scope;
  final bool contained;
  final List<_SuppliedHeaderControl> collectionControls;
  final FocusNode? collectionRecoveryFocusNode;
  final FocusNode? collectionDisclosureFocusNode;

  @override
  Widget build(BuildContext context) {
    final controller = useExpansibleController();
    useListenable(controller);
    useEffect(() {
      if (header.initiallyExpanded ?? true) {
        controller.expand();
      } else {
        controller.collapse();
      }
      return null;
    }, [header.initiallyExpanded]);
    final expanded = controller.isExpanded;
    void toggleExpanded() {
      _CollectionInteractionScope.invalidateAncestors(context);
      controller.toggle();
    }

    return PortableDiagnosticAnchor(
      node: PortableDiagnosticNode(
        kind: PortableDiagnosticNodeKind.header,
        observations: header.binding == null
            ? const []
            : [
                PortableDiagnosticObservation(
                  target: scope.diagnosticTarget(header.binding!),
                  value: scope.read(header.binding!),
                ),
              ],
      ),
      builder: (context, summary, owner) {
        final raw = [
          for (final item in header.items)
            _ScopedHeaderDeclaration(item: item, scope: scope),
        ];
        final supplied = _remainingCollectionControls(raw, collectionControls);
        final items = _items(context);
        final before = items
            .where(
              (item) =>
                  item.placement.kind ==
                  skir.HeaderActionPlacement_kind.beforeTitleConst,
            )
            .toList();
        final after = items
            .where(
              (item) =>
                  item.placement.kind ==
                  skir.HeaderActionPlacement_kind.afterTitleConst,
            )
            .toList();
        final end = items
            .where(
              (item) =>
                  item.placement.kind ==
                      skir.HeaderActionPlacement_kind.endConst ||
                  item.placement.kind ==
                      skir.HeaderActionPlacement_kind.unknown,
            )
            .toList();
        final title = _title(context);
        final description = header.description == null
            ? null
            : _string(scope, header.description!);
        final collapsible = header.initiallyExpanded != null;
        final contentPadding = header.contentPadding == null
            ? EdgeInsets.symmetric(
                horizontal: context.spacing.space2,
                vertical: context.spacing.space1,
              )
            : _presentationInsets(header.contentPadding);
        final headerWidget = Material(
          animationDuration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 120),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(
              top: context.shapes.mediumRadius,
              bottom: expanded ? Radius.zero : context.shapes.mediumRadius,
            ),
          ),
          color: context.colors.surface.withValues(alpha: 0),
          child: InkWell(
            onTap: collapsible && scope.enabled ? toggleExpanded : null,
            borderRadius: context.shapes.mediumBorderRadius,
            child: Padding(
              padding: header.headerPadding == null
                  ? EdgeInsets.symmetric(
                      horizontal: context.spacing.space2,
                      vertical: context.spacing.space1,
                    )
                  : _presentationInsets(header.headerPadding),
              child: LayoutBuilder(
                builder: (context, constraints) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _PortableHeaderRow(
                      before: [
                        if (collapsible)
                          _expandButton(expanded, toggleExpanded),
                        ElasticSwitcher(
                          child: summary.isEmpty
                              ? null
                              : Padding(
                                  padding: EdgeInsets.only(
                                    right: context.spacing.space3,
                                  ),
                                  child: PortableDiagnosticHeaderMarker(
                                    summary: summary,
                                  ),
                                ),
                        ),
                        for (final item in before) item.widget,
                        for (final item in supplied)
                          if (item.command is _ReorderCommand)
                            item.build(context),
                      ],
                      title: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: constraints.maxWidth,
                        ),
                        child: title,
                      ),
                      after: [
                        for (final item in after) item.widget,
                        for (final item in supplied)
                          if (item.command is! _ReorderCommand)
                            item.build(context),
                      ],
                      end: [for (final item in end) item.widget],
                    ),
                    if (description != null)
                      Padding(
                        padding: EdgeInsets.only(top: context.spacing.space1),
                        child: switch (description) {
                          _ResolvedValue(:final value) when value.isNotEmpty =>
                            Text(
                              value,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          _ResolvedFailure(:final message) => _diagnostic(
                            message,
                          ),
                          _ => const SizedBox.shrink(),
                        },
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
        final plainTitle = _plainTitle();
        final bodyWidget = Padding(
          padding: contentPadding,
          child: plainTitle == null
              ? body
              : _PortableHeaderTitle(title: plainTitle, child: body),
        );
        final severity = summary.highestSeverity;
        final color = severity?.color(context);
        final fill =
            (severity == skir.DiagnosticSeverity.error
                    ? context.theme.colorScheme.errorContainer
                    : color)
                ?.withValues(alpha: 0.18);
        final headerContent = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            headerWidget,
            PortableDiagnosticMessages(diagnostics: summary.direct, fill: fill),
          ],
        );
        final content = AnimatedContainer(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 120),
          decoration: BoxDecoration(
            color: fill ?? context.colors.surface.withValues(alpha: 0),
            borderRadius: context.shapes.mediumBorderRadius,
            border: color != null && !expanded
                ? Border.all(color: color.withValues(alpha: 0.8))
                : null,
          ),
          padding: EdgeInsets.only(
            bottom: severity != null && expanded ? context.spacing.space1 : 0,
          ),
          child: collapsible
              ? Expansible(
                  controller: controller,
                  animationStyle: AnimationStyle(
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 240),
                    curve: Curves.easeOut,
                  ),
                  maintainState: true,
                  headerBuilder: (context, animation) {
                    return headerContent;
                  },
                  bodyBuilder: (context, animation) {
                    return ExcludeFocus(
                      excluding: !expanded,
                      child: bodyWidget,
                    );
                  },
                  expansibleBuilder: (context, header, body, animation) {
                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [header, body],
                    );
                  },
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [headerContent, bodyWidget],
                ),
        );
        return contained
            ? content
            : DepthBox(enabled: collapsible, child: content);
      },
    );
  }

  Widget _expandButton(bool expanded, VoidCallback toggleExpanded) {
    return Button.icon(
      focusNode: collectionDisclosureFocusNode ?? collectionRecoveryFocusNode,
      label: expanded ? "Collapse" : "Expand",
      icon: Icon(expanded ? Icons.expand_less : Icons.expand_more),
      onPressed: scope.enabled ? toggleExpanded : null,
    );
  }

  Widget _title(BuildContext context) => switch (header.title) {
    skir.PresentationHeaderTitle_textWrapper(:final value) => switch (_string(
      scope,
      value,
    )) {
      _ResolvedValue(:final value) => SectionTitle(title: value),
      _ResolvedFailure(:final message) => _diagnostic(message),
    },
    skir.PresentationHeaderTitle_presentationWrapper(:final value) =>
      PortablePresentationNodeRenderer(node: value, scope: scope),
    _ => _diagnostic("The presentation header title is unavailable"),
  };

  String? _plainTitle() => switch (header.title) {
    skir.PresentationHeaderTitle_textWrapper(:final value) => switch (_string(
      scope,
      value,
    )) {
      _ResolvedValue(:final value) => value,
      _ => null,
    },
    _ => null,
  };

  List<_AuthoredHeaderItem> _items(BuildContext context) {
    final resolved = <_AuthoredHeaderItem>[];
    var order = 0;
    var recoveryAttached = false;
    final contributed = collectionControls
        .map((item) => item.command)
        .nonNulls
        .toSet();
    for (final item in header.items) {
      final command = _ScopedHeaderDeclaration(
        item: item,
        scope: scope,
      ).command;
      final pinned = command != null && contributed.contains(command);
      final currentOrder = order++;
      switch (item) {
        case skir.HeaderItem_buttonWrapper(:final value):
          final placement = pinned
              ? skir.HeaderActionPlacement.afterTitle
              : value.placement;
          final visible = _boolean(scope, value.visibleIf, fallback: true);
          if (visible case _ResolvedValue(value: false)) continue;
          if (visible case _ResolvedFailure(:final message)) {
            resolved.add(
              _failureItem(context, message, placement, currentOrder),
            );
            continue;
          }
          final labelResult = _string(scope, value.label);
          if (labelResult case _ResolvedFailure(:final message)) {
            resolved.add(
              _failureItem(context, message, placement, currentOrder),
            );
            continue;
          }
          final label = (labelResult as _ResolvedValue<String>).value;
          final told = _consequence(value.consequence);
          if (told case _ResolvedFailure(:final message)) {
            resolved.add(
              _failureItem(context, message, placement, currentOrder),
            );
            continue;
          }
          final consequence =
              (told as _ResolvedValue<ActionConsequence?>).value;
          final iconName = _resolvedString(value.icon);
          final tooltipResult = value.tooltip == null
              ? _ResolvedValue(label)
              : _string(scope, value.tooltip!);
          final enabledResult = _boolean(
            scope,
            value.enabledIf,
            fallback: true,
          );
          final enabled =
              scope.canExecuteActionFor(value.action) &&
              enabledResult is _ResolvedValue<bool> &&
              enabledResult.value;
          final reason = scope.unavailableReasonOf(value.action);
          final tooltip = switch (enabledResult) {
            _ResolvedFailure(:final message) => message,
            _ when reason != null => reason,
            _ => switch (tooltipResult) {
              _ResolvedValue(:final value) => value,
              _ResolvedFailure(:final message) => message,
            },
          };
          final destructive =
              value.tone.kind == skir.HeaderActionTone_kind.destructiveConst;
          final focusNode =
              pinned &&
                  !recoveryAttached &&
                  header.initiallyExpanded == null &&
                  enabled
              ? collectionRecoveryFocusNode
              : null;
          recoveryAttached = recoveryAttached || focusNode != null;
          final button = Builder(
            builder: (buttonContext) {
              void activate() => _invokeAction(
                context,
                buttonContext,
                value.action,
                _readFirst(label, consequence),
                destructive: destructive,
              );
              final hold = consequence?.pressHold();
              final icon = iconName == null
                  ? const Icon(Icons.more_horiz)
                  : Icones(iconName);
              final color = destructive || (consequence?.isForGood ?? false)
                  ? context.colors.danger
                  : null;
              if (pinned) {
                return Button.icon(
                  focusNode: focusNode,
                  label: label,
                  icon: icon,
                  tooltip: tooltip,
                  color: color,
                  hold: hold,
                  onPressed: enabled ? activate : null,
                );
              }
              return Button(
                tooltip: tooltip,
                label: label,
                icon: icon,
                strength: ButtonStrength.plain,
                color: color,
                hold: hold,
                onPressed: enabled ? activate : null,
              );
            },
          );
          resolved.add(
            _AuthoredHeaderItem(
              widget: button,
              placement: placement,
              priority: _priority(value.priority),
              order: currentOrder,
            ),
          );
        case skir.HeaderItem_booleanToggleWrapper(:final value):
          final visible = _boolean(scope, value.visibleIf, fallback: true);
          if (visible case _ResolvedValue(value: false)) continue;
          final label = _string(scope, value.label);
          final checked = _boolean(scope, value.checked);
          final told = _consequence(value.consequence);
          final failure = switch ((visible, label, checked, told)) {
            (_ResolvedFailure(:final message), _, _, _) => message,
            (_, _ResolvedFailure(:final message), _, _) => message,
            (_, _, _ResolvedFailure(:final message), _) => message,
            (_, _, _, _ResolvedFailure(:final message)) => message,
            _ => null,
          };
          if (failure != null) {
            resolved.add(
              _failureItem(context, failure, value.placement, currentOrder),
            );
            continue;
          }
          final labelValue = (label as _ResolvedValue<String>).value;
          final checkedValue = (checked as _ResolvedValue<bool>).value;
          final consequence =
              (told as _ResolvedValue<ActionConsequence?>).value;
          final enabledResult = _boolean(
            scope,
            value.enabledIf,
            fallback: true,
          );
          final enabled =
              scope.canExecuteActionFor(value.action) &&
              enabledResult is _ResolvedValue<bool> &&
              enabledResult.value;
          final tooltip = switch (enabledResult) {
            _ResolvedFailure(:final message) => message,
            _ =>
              scope.unavailableReasonOf(value.action) ??
                  switch (value.tooltip) {
                    null => null,
                    final tooltip => switch (_string(scope, tooltip)) {
                      _ResolvedValue(:final value) => value,
                      _ResolvedFailure(:final message) => message,
                    },
                  },
          };
          final checkbox = Builder(
            builder: (checkboxContext) {
              void toggle() => _invokeAction(
                context,
                checkboxContext,
                value.action,
                _readFirst(labelValue, consequence),
              );
              // A checkbox flips at a click, so one to hold is a button.
              if (consequence?.pressHold() case final hold?) {
                return Button.icon(
                  label: labelValue,
                  icon: Icon(
                    checkedValue
                        ? Icons.check_box_rounded
                        : Icons.check_box_outline_blank_rounded,
                  ),
                  selected: checkedValue,
                  color: _consequenceColor(context, consequence),
                  hold: hold,
                  onPressed: enabled ? toggle : null,
                );
              }
              return Checkbox(
                value: checkedValue,
                semanticLabel: labelValue,
                onChanged: enabled ? (_) => toggle() : null,
              );
            },
          );
          resolved.add(
            _AuthoredHeaderItem(
              widget: tooltip == null
                  ? checkbox
                  : Tooltip(message: tooltip, child: checkbox),
              placement: value.placement,
              priority: _priority(value.priority),
              order: currentOrder,
            ),
          );
        case skir.HeaderItem_reorderHandleWrapper(:final value):
          final visible = _boolean(scope, value.visibleIf, fallback: true);
          if (visible case _ResolvedValue(value: false)) continue;
          final label = _string(scope, value.label);
          final target = _reorderTarget(value.source);
          final failure = switch ((visible, label, target)) {
            (_ResolvedFailure(:final message), _, _) => message,
            (_, _ResolvedFailure(:final message), _) => message,
            (_, _, null) =>
              "The reorder source is not a current collection item",
            _ => null,
          };
          if (failure != null) {
            resolved.add(
              _failureItem(
                context,
                failure,
                skir.HeaderActionPlacement.beforeTitle,
                currentOrder,
              ),
            );
            continue;
          }
          final actualTarget = target!;
          final labelValue = (label as _ResolvedValue<String>).value;
          final enabledResult = _boolean(
            scope,
            value.enabledIf,
            fallback: true,
          );
          final enabled =
              scope.canExecuteAction &&
              enabledResult is _ResolvedValue<bool> &&
              enabledResult.value;
          final tooltip = switch (enabledResult) {
            _ResolvedFailure(:final message) => message,
            _ =>
              value.tooltip == null
                  ? labelValue
                  : switch (_string(scope, value.tooltip!)) {
                      _ResolvedValue(:final value) => value,
                      _ResolvedFailure(:final message) => message,
                    },
          };
          resolved.add(
            _AuthoredHeaderItem(
              widget: _AuthoredReorderHandle(
                index: actualTarget.index,
                label: tooltip,
                enabled: enabled,
                canMoveEarlier: actualTarget.index > 0,
                canMoveLater:
                    actualTarget.index < actualTarget.items.length - 1,
                onMoveEarlier: () => _moveReorderTarget(
                  context,
                  actualTarget,
                  after: actualTarget.index == 1
                      ? null
                      : actualTarget.items[actualTarget.index - 2].id,
                ),
                onMoveLater: () => _moveReorderTarget(
                  context,
                  actualTarget,
                  after: actualTarget.items[actualTarget.index + 1].id,
                ),
              ),
              placement: skir.HeaderActionPlacement.beforeTitle,
              priority: 0,
              order: currentOrder,
            ),
          );
        case skir.HeaderItem_unknown():
      }
    }
    resolved.sort((left, right) {
      final priority = right.priority.compareTo(left.priority);
      return priority == 0 ? left.order.compareTo(right.order) : priority;
    });
    return resolved;
  }

  _AuthoredHeaderItem _failureItem(
    BuildContext context,
    String message,
    skir.HeaderActionPlacement placement,
    int order,
  ) => _AuthoredHeaderItem(
    widget: Tooltip(
      message: message,
      child: Icon(
        Icons.warning_amber_rounded,
        color: Theme.of(context).colorScheme.error,
        semanticLabel: message,
      ),
    ),
    placement: placement,
    priority: 0,
    order: order,
  );

  _AuthoredReorderTarget? _reorderTarget(skir.BindingRef source) {
    final resolved = scope.sourceReference(source);
    if (resolved == null) return null;
    final segments = resolved.path.segments.toList(growable: false);
    final last = segments.lastOrNull;
    if (last is! skir.PathSegment_itemWrapper) return null;
    final item = last.value.id;
    final containing = skir.BindingRef(
      bindingId: resolved.bindingId,
      path: skir.ValuePath(segments: segments.take(segments.length - 1)),
    );
    final items = scope.read(containing)?.authoredItems?.toList();
    if (items == null) return null;
    final index = items.indexWhere((candidate) => candidate.id == item);
    if (index < 0) return null;
    return _AuthoredReorderTarget(
      containing: containing,
      item: item,
      items: items,
      index: index,
    );
  }

  void _moveReorderTarget(
    BuildContext context,
    _AuthoredReorderTarget target, {
    required skir.ItemId? after,
  }) {
    _CollectionInteractionScope.invalidateAncestors(context);
    scope.moveListItem(target.containing, target.item, after);
  }

  int _priority(skir.ExpressionNode? value) {
    if (value == null) return 0;
    return switch (scope.evaluate(value)) {
      PortableExpressionAvailable(:final value) =>
        switch (value.authoredPayload) {
          skir.DataValue_integerWrapper(:final value) =>
            BigInt.tryParse(value)?.toInt() ?? 0,
          skir.DataValue_floatWrapper(:final value) => value.round(),
          _ => 0,
        },
      _ => 0,
    };
  }

  String? _resolvedString(skir.ExpressionNode value) =>
      switch (scope.evaluate(value)) {
        PortableExpressionAvailable(:final value) => value.authoredString,
        _ => null,
      };

  /// What [consequence] says here, or why that cannot be told.
  _Resolved<ActionConsequence?> _consequence(skir.Consequence? consequence) {
    try {
      return _ResolvedValue(scope.consequenceOf(consequence));
    } on PresentationValueFailure catch (failure) {
      return _ResolvedFailure(failure.message);
    }
  }

  void _invokeAction(
    BuildContext declarationContext,
    BuildContext occurrenceContext,
    skir.EditorAction action,
    _ReadFirst? readFirst, {
    bool destructive = false,
  }) {
    final menu = _CollectionMenuInvocation.maybeOf(occurrenceContext);
    final row = menu?.row ?? _CollectionRowContext.maybeOf(occurrenceContext);
    final local =
        row?.focus?.matchesLocalRemoval(row.row, scope, action) ?? false;
    final origin = local
        ? menu != null
              ? menu.origin
              : row?.focus?.captureOrigin(row.row)
        : null;
    unawaited(
      _runAction(
        declarationContext,
        action,
        readFirst,
        destructive: destructive,
        actionRow: row,
        removalRow: local ? row : null,
        removalOrigin: origin,
        closeMenu: menu?.close,
      ),
    );
  }

  Future<void> _runAction(
    BuildContext context,
    skir.EditorAction editorAction,
    _ReadFirst? readFirst, {
    bool destructive = false,
    _CollectionRowBinding? actionRow,
    _CollectionRowBinding? removalRow,
    _CollectionActionOrigin? removalOrigin,
    VoidCallback? closeMenu,
  }) async {
    closeMenu?.call();
    if (readFirst case (:final label, :final consequence)?) {
      final agreed = await ConsequenceDialog.ask(
        context,
        label: label,
        consequence: consequence,
        destructive: destructive,
      );
      if (!agreed) return;
    }
    if (!context.mounted) return;
    final recovery = removalRow?.focus;
    if (recovery != null &&
        recovery.matchesLocalRemoval(removalRow!.row, scope, editorAction)) {
      if (closeMenu != null || readFirst != null) {
        await WidgetsBinding.instance.endOfFrame;
        if (!context.mounted) return;
      }
      await recovery.removeLocal(
        row: removalRow.row,
        scope: scope,
        action: editorAction,
        origin: removalOrigin,
      );
      return;
    }
    actionRow?.focus?.invalidateInteraction();
    _CollectionInteractionScope.invalidateAncestors(context);
    await scope.executeAction(editorAction);
  }
}

typedef _ReadFirst = ({String label, ActionConsequence consequence});

/// What a person reads before the action called [label], if anything.
_ReadFirst? _readFirst(String label, ActionConsequence? consequence) =>
    consequence?.readFirst == null
    ? null
    : (label: label, consequence: consequence!);

final class _PortableHeaderTitle extends InheritedWidget {
  const _PortableHeaderTitle({required this.title, required super.child});

  final String title;

  static String? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_PortableHeaderTitle>()?.title;

  @override
  bool updateShouldNotify(covariant _PortableHeaderTitle oldWidget) =>
      title != oldWidget.title;
}

final class _AuthoredHeaderItem {
  const _AuthoredHeaderItem({
    required this.widget,
    required this.placement,
    required this.priority,
    required this.order,
  });

  final Widget widget;
  final skir.HeaderActionPlacement placement;
  final int priority;
  final int order;
}

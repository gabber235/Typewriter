part of "../portable_presentation_renderer.dart";

Widget _row({
  required skir.AxisChildrenLayout layout,
  required List<Widget> children,
  double spacing = 0,
}) {
  final row = _flex(
    layout: layout,
    vertical: false,
    spacing: spacing,
    children: children,
  );
  if (!layout.clipOverflow) return row;
  return UnconstrainedBox(
    alignment: Alignment.centerLeft,
    constrainedAxis: Axis.vertical,
    clipBehavior: Clip.antiAlias,
    child: row,
  );
}

Flex _flex({
  required skir.AxisChildrenLayout layout,
  required bool vertical,
  required List<Widget> children,
  MainAxisSize mainAxisSize = MainAxisSize.min,
  double spacing = 0,
}) => RoomFlex(
  direction: vertical ? Axis.vertical : Axis.horizontal,
  mainAxisSize: mainAxisSize,
  mainAxisAlignment: _mainAxis(layout.mainAxisAlignment),
  crossAxisAlignment: _crossAxis(layout.crossAxisAlignment),
  spacing: spacing,
  children: children,
);

Widget _wrap(skir.WrapChildrenLayout layout, List<Widget> children) =>
    layout.folds
    ? FoldWrap(
        spacing: layout.spacing,
        lineSpacing: layout.runSpacing,
        folded: _Folded.new,
        children: children,
      )
    : Wrap(
        spacing: layout.spacing,
        runSpacing: layout.runSpacing,
        alignment: _wrapAlignment(layout.mainAxisAlignment),
        crossAxisAlignment: _wrapCrossAlignment(layout.crossAxisAlignment),
        children: children,
      );

/// Says how many more there are than have room.
class _Folded extends StatelessWidget {
  const _Folded(this.count);

  final int count;

  @override
  Widget build(BuildContext context) => Text(
    "+$count",
    maxLines: 1,
    softWrap: false,
    style: context.theme.textTheme.chipLabel?.copyWith(
      color: Surface.foregroundOf(context),
    ),
  );
}

extension _PortableLayoutRendering on PortablePresentationNodeRenderer {
  Widget _renderChildren(
    BuildContext context,
    skir.ChildrenElement element,
    PortablePresentationScope childScope, {
    required bool fillAvailableSpace,
  }) => switch (element) {
    skir.ChildrenElement_columnWrapper(:final value) => _axis(
      context,
      value,
      childScope,
      vertical: true,
      fillAvailableSpace: fillAvailableSpace,
    ),
    skir.ChildrenElement_rowWrapper(:final value) => _axis(
      context,
      value,
      childScope,
      vertical: false,
      fillAvailableSpace: fillAvailableSpace,
    ),
    skir.ChildrenElement_wrapWrapper(:final value) => _wrap(value.layout, [
      for (final child in value.children)
        PortablePresentationNodeRenderer(node: child, scope: childScope),
    ]),
    skir.ChildrenElement_gridWrapper(:final value) => _presentationGrid(
      value.layout,
      children: [
        for (final child in value.children)
          PortablePresentationNodeRenderer(node: child, scope: childScope),
      ],
    ),
    skir.ChildrenElement_stackWrapper(:final value) => _renderStack(
      value,
      childScope,
    ),
    _ => _diagnostic("Children layout ${element.kind.name} is not implemented"),
  };

  /// The space a layout asks for. One that asks for none still keeps its fields
  /// apart: fields that touch read as one.
  double _fieldGap(
    BuildContext context,
    skir.AxisChildrenElement element, {
    required bool vertical,
  }) {
    final asked = element.layout.spacing;
    if (asked != 0) return asked;
    final shown = [for (final child in element.children) ?child.shown];
    if (!shown.any((child) => child.holdsFields)) return asked;
    if (!vertical) return context.spacing.space2;
    // Rows of small fields, such as a position, belong together.
    return shown.every((child) => child.isFieldRow || child.isRemainder)
        ? context.spacing.space2
        : context.spacing.space4;
  }

  Widget _axis(
    BuildContext context,
    skir.AxisChildrenElement element,
    PortablePresentationScope childScope, {
    required bool vertical,
    required bool fillAvailableSpace,
    double? spacing,
    Widget Function(skir.PresentationNode, Widget)? decorateItem,
  }) {
    final gap = spacing ?? _fieldGap(context, element, vertical: vertical);
    if (spacing != null && (!spacing.isFinite || spacing < 0)) {
      throw const PresentationValueFailure(
        "Collection spacing must be finite and nonnegative",
      );
    }
    Widget renderItem(skir.PresentationNode item, {bool fill = false}) {
      final content = PortablePresentationNodeRenderer(
        node: item,
        scope: childScope,
        fillAvailableSpace: fill,
      );
      return decorateItem?.call(item, content) ?? content;
    }

    Widget buildAxis(double? fixedChildMaximumHeight) {
      final children = <Widget>[];
      final forwardsViewport =
          vertical && fillAvailableSpace && element.children.length == 1;
      var first = true;
      for (final child in element.children) {
        if (child.shown case final node?
            when childScope.leavesOut(node) ||
                _isHidden(node, childScope) ||
                _hasNothingLeft(node, childScope)) {
          continue;
        }
        if (!first && gap > 0) {
          children.add(
            SizedBox(
              width: vertical ? null : gap,
              height: vertical ? gap : null,
            ),
          );
        }
        first = false;
        var rendered = switch (child) {
          skir.AxisChild_fixedWrapper(:final value) => renderItem(
            value,
            fill: forwardsViewport,
          ),
          skir.AxisChild_flexibleWrapper(:final value) => Flexible(
            flex: value.flex <= 0 ? 1 : value.flex,
            fit: value.fit == skir.FlexFit.tight
                ? FlexFit.tight
                : FlexFit.loose,
            child: renderItem(value.child),
          ),
          _ => _diagnostic("The axis child is unknown"),
        };
        if (fixedChildMaximumHeight != null &&
            child is skir.AxisChild_fixedWrapper) {
          rendered = ConstrainedBox(
            constraints: BoxConstraints(maxHeight: fixedChildMaximumHeight),
            child: rendered,
          );
        }
        children.add(
          forwardsViewport && child is skir.AxisChild_fixedWrapper
              ? Expanded(child: rendered)
              : rendered,
        );
      }
      if (vertical) {
        return _flex(
          layout: element.layout,
          vertical: true,
          mainAxisSize: fillAvailableSpace
              ? MainAxisSize.max
              : MainAxisSize.min,
          children: children,
        );
      }
      return _row(layout: element.layout, children: children);
    }

    if (!vertical || element.children.length != 1) return buildAxis(null);
    return LayoutBuilder(
      builder: (context, constraints) => buildAxis(
        constraints.hasBoundedHeight ? constraints.maxHeight : null,
      ),
    );
  }

  /// Whether [node] shows nothing now, so nothing keeps room for it either.
  bool _isHidden(skir.PresentationNode node, PortablePresentationScope scope) =>
      switch (node.element) {
        skir.PresentationElement_conditionalWrapper(:final value)
            when value.whenFalse == null && node.header == null =>
          switch (_boolean(scope, value.condition)) {
            _ResolvedValue(:final value) => !value,
            _ResolvedFailure() => false,
          },
        _ => false,
      };

  Widget _renderConditional(
    skir.ConditionalElement element,
    PortablePresentationScope childScope,
  ) {
    final condition = _boolean(childScope, element.condition);
    return switch (condition) {
      _ResolvedValue(value: true) => PortablePresentationNodeRenderer(
        node: element.whenTrue,
        scope: childScope,
      ),
      _ResolvedValue(value: false) when element.whenFalse != null =>
        PortablePresentationNodeRenderer(
          node: element.whenFalse!,
          scope: childScope,
        ),
      _ResolvedValue() => const SizedBox.shrink(),
      _ResolvedFailure(:final message) => _diagnostic(message),
    };
  }

  /// Direct binding reads project item locations and writers into the child
  /// scope. Computed sequences supply local values only; evaluation does not
  /// invent editable provenance for their items. Map repetition uses row values.
  Widget _renderRepeated(
    skir.RepeatedElement element,
    PortablePresentationScope childScope,
  ) {
    final evaluated = childScope.evaluate(element.source);
    if (evaluated is! PortableExpressionAvailable) {
      return _diagnostic("The repeated value is unavailable");
    }
    final rows = switch (evaluated.value.authoredPayload) {
      skir.DataValue_listValueWrapper(:final value) ||
      skir.DataValue_setValueWrapper(:final value) => [
        for (final item in value.items)
          (id: item.id, value: item.value, mapValue: false),
      ],
      skir.DataValue_mapValueWrapper(:final value) => [
        for (final row in value.rows)
          (id: row.id, value: row.value, mapValue: true),
      ],
      _ => null,
    };
    if (rows == null) {
      return _diagnostic("The repeated value is not a collection");
    }
    if (rows.isEmpty) {
      final empty = element.presentation.empty;
      return empty == null
          ? const SizedBox.shrink()
          : PortablePresentationNodeRenderer(node: empty, scope: childScope);
    }
    final children = <Widget>[];
    final itemScopes = <PortablePresentationScope>[];
    final source = switch (element.source) {
      skir.ExpressionNode_inputWrapper(:final value) => skir.BindingRef(
        bindingId: value.binding,
        path: value.path,
      ),
      _ => null,
    };
    for (final indexed in rows.indexed) {
      if (indexed.$1 > 0 && element.presentation.separator != null) {
        children.add(
          PortablePresentationNodeRenderer(
            node: element.presentation.separator!,
            scope: childScope,
          ),
        );
        itemScopes.add(childScope);
      }
      final row = indexed.$2;
      final rowReference = source == null
          ? null
          : skir.BindingRef(
              bindingId: source.bindingId,
              path: skir.ValuePath(
                segments: [
                  ...source.path.segments,
                  skir.PathSegment.createItem(id: row.id),
                  if (row.mapValue) skir.PathSegment.mapValue,
                ],
              ),
            );
      final itemScope = rowReference == null
          ? childScope.declare(
              element.itemBinding,
              row.value,
              authoredOrigin: node.nodeId,
            )
          : childScope.withBinding(rowReference, element.itemBinding);
      children.add(
        itemScope == null
            ? _diagnostic("The repeated collection item is unavailable")
            : PortablePresentationNodeRenderer(
                node: element.presentation.item,
                scope: itemScope,
              ),
      );
      itemScopes.add(itemScope ?? childScope);
    }
    return _renderSequence(
      children,
      element.presentation.layout,
      childScope,
      itemScopes: itemScopes,
    );
  }

  Widget _renderSequence(
    List<Widget> children,
    skir.SequenceLayout layout,
    PortablePresentationScope childScope, {
    List<PortablePresentationScope>? itemScopes,
  }) => switch (layout) {
    skir.SequenceLayout_childrenWrapper(:final value) =>
      _renderSequenceChildren(children, value),
    skir.SequenceLayout_hierarchyWrapper(:final value) =>
      value.renderPortableHierarchy(
        scope: childScope,
        itemScopes: itemScopes ?? List.filled(children.length, childScope),
        children: children,
      ),
    _ => _diagnostic("The sequence layout is unavailable"),
  };

  Widget _renderSequenceChildren(
    List<Widget> children,
    skir.ChildrenLayout layout,
  ) => switch (layout) {
    skir.ChildrenLayout_columnWrapper(:final value) => _flex(
      layout: value,
      vertical: true,
      spacing: value.spacing,
      children: children,
    ),
    skir.ChildrenLayout_rowWrapper(:final value) => _row(
      layout: value,
      children: children,
      spacing: value.spacing,
    ),
    skir.ChildrenLayout_wrapWrapper(:final value) => _wrap(value, children),
    skir.ChildrenLayout_gridWrapper(:final value) => _presentationGrid(
      value,
      children: children,
    ),
    skir.ChildrenLayout.stack => Stack(children: children),
    _ => _diagnostic("The repeated children layout is unavailable"),
  };

  Widget _renderAdaptiveLeading(
    skir.AdaptiveLeadingElement element,
    PortablePresentationScope childScope,
  ) => LayoutBuilder(
    builder: (context, constraints) {
      if (!constraints.hasBoundedWidth) {
        return _diagnostic("Adaptive leading requires finite maximum width");
      }
      return AdaptiveLeadingLayout(
        leading: PortablePresentationNodeRenderer(
          node: element.leading,
          scope: childScope,
        ),
        center: element.center == null
            ? null
            : PortablePresentationNodeRenderer(
                node: element.center!,
                scope: childScope,
              ),
        suffix: element.suffix == null
            ? null
            : PortablePresentationNodeRenderer(
                node: element.suffix!,
                scope: childScope,
              ),
        padding: _presentationInsets(element.padding),
        compactPadding: _presentationInsets(element.compactPadding),
        gap: element.gap,
        minCenterWidth: element.minimumCenterWidth,
        alignment:
            ResourceRoom.maybeOf(context)?.beside ?? CrossAxisAlignment.center,
      );
    },
  );

  Widget _renderContainer(
    BuildContext context,
    skir.ContainerLayout container,
    PortablePresentationScope childScope,
  ) {
    final sheet = container.shape == skir.PresentationContainerShape.sheet;
    final surface = _PresentationSurface(
      style: container,
      scope: childScope,
      diagnostic: _diagnostic,
      child: PortablePresentationNodeRenderer(
        node: container.child,
        scope: childScope,
        // Words on a sheet take the height they need, and scroll.
        fillAvailableSpace: fillAvailableSpace && !sheet,
      ),
    );
    return sheet && fillAvailableSpace
        ? SizedBox.expand(child: surface)
        : surface;
  }

  Widget _renderAlignment(
    skir.AlignmentLayout layout,
    PortablePresentationScope childScope,
  ) => Align(
    alignment: _presentationAlignment(layout.alignment),
    widthFactor: fillAvailableSpace ? null : 1,
    heightFactor: fillAvailableSpace ? null : 1,
    child: PortablePresentationNodeRenderer(
      node: layout.child,
      scope: childScope,
    ),
  );

  Widget _renderSection(
    BuildContext context,
    skir.SectionLayout section,
    PortablePresentationScope childScope,
  ) {
    return PortablePresentationNodeRenderer(
      node: section.child,
      scope: childScope,
    );
  }

  Widget _decorateSection(
    BuildContext context,
    skir.SectionLayout section,
    PortablePresentationScope childScope,
    Widget child,
  ) {
    final border = _border(context, section.border, childScope);
    return DepthBox(
      child: border == null
          ? child
          : DecoratedBox(
              decoration: BoxDecoration(
                border: border,
                borderRadius: context.shapes.mediumBorderRadius,
              ),
              child: child,
            ),
    );
  }

  Widget _renderSpacer(
    skir.SpacerLayout spacer,
    PortablePresentationScope childScope,
  ) => SizedBox(
    width: _number(childScope, spacer.width),
    height: _number(childScope, spacer.height),
  );
}

final class _AuthoredTabs extends StatefulWidget {
  const _AuthoredTabs({required this.tabs, required this.scope});

  final skir.TabsLayout tabs;
  final PortablePresentationScope scope;

  @override
  State<_AuthoredTabs> createState() => _AuthoredTabsState();
}

final class _AuthoredTabsState extends State<_AuthoredTabs> {
  late String? _selected;

  @override
  void initState() {
    super.initState();
    _selected = _initialSelection();
  }

  @override
  void didUpdateWidget(covariant _AuthoredTabs oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.tabs.tabs.every((tab) => tab.tabId != _selected)) {
      _selected = _initialSelection();
    }
  }

  String? _initialSelection() {
    final requested = widget.tabs.initiallySelectedTabId;
    if (requested != null &&
        widget.tabs.tabs.any((tab) => tab.tabId == requested)) {
      return requested;
    }
    return widget.tabs.tabs.firstOrNull?.tabId;
  }

  @override
  Widget build(BuildContext context) {
    final tabs = widget.tabs.tabs.toList(growable: false);
    if (tabs.isEmpty) return _diagnostic("The tab layout has no tabs");
    final selected = tabs.firstWhere(
      (tab) => tab.tabId == _selected,
      orElse: () => tabs.first,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: _tabSpacing(widget.tabs.spacing, context.spacing.space2),
          children: [
            for (final tab in tabs)
              _ConfiguredTab(
                tab: tab,
                selected: tab.tabId == selected.tabId,
                appearance: widget.tabs.appearance,
                scope: widget.scope,
                onSelected: widget.scope.enabled
                    ? () => setState(() => _selected = tab.tabId)
                    : null,
              ),
          ],
        ),
        SizedBox(
          height: _tabSpacing(
            widget.tabs.contentSpacing,
            context.spacing.space2,
          ),
        ),
        PortablePresentationNodeRenderer(
          node: selected.child,
          scope: widget.scope,
        ),
      ],
    );
  }
}

MainAxisAlignment _mainAxis(skir.MainAxisAlignment value) => switch (value) {
  skir.MainAxisAlignment.center => MainAxisAlignment.center,
  skir.MainAxisAlignment.end => MainAxisAlignment.end,
  skir.MainAxisAlignment.spaceBetween => MainAxisAlignment.spaceBetween,
  skir.MainAxisAlignment.spaceAround => MainAxisAlignment.spaceAround,
  skir.MainAxisAlignment.spaceEvenly => MainAxisAlignment.spaceEvenly,
  _ => MainAxisAlignment.start,
};

CrossAxisAlignment _crossAxis(skir.CrossAxisAlignment value) => switch (value) {
  skir.CrossAxisAlignment.center => CrossAxisAlignment.center,
  skir.CrossAxisAlignment.end => CrossAxisAlignment.end,
  skir.CrossAxisAlignment.stretch => CrossAxisAlignment.stretch,
  _ => CrossAxisAlignment.start,
};

WrapAlignment _wrapAlignment(skir.MainAxisAlignment value) => switch (value) {
  skir.MainAxisAlignment.center => WrapAlignment.center,
  skir.MainAxisAlignment.end => WrapAlignment.end,
  skir.MainAxisAlignment.spaceBetween => WrapAlignment.spaceBetween,
  skir.MainAxisAlignment.spaceAround => WrapAlignment.spaceAround,
  skir.MainAxisAlignment.spaceEvenly => WrapAlignment.spaceEvenly,
  _ => WrapAlignment.start,
};

WrapCrossAlignment _wrapCrossAlignment(skir.CrossAxisAlignment value) =>
    switch (value) {
      skir.CrossAxisAlignment.center => WrapCrossAlignment.center,
      skir.CrossAxisAlignment.end => WrapCrossAlignment.end,
      _ => WrapCrossAlignment.start,
    };

Widget _presentationGrid(
  skir.GridChildrenLayout layout, {
  required List<Widget> children,
}) => LayoutBuilder(
  builder: (context, constraints) {
    if (!constraints.hasBoundedWidth) {
      return Wrap(
        spacing: layout.horizontalSpacing,
        runSpacing: layout.verticalSpacing,
        children: children,
      );
    }
    final columns = layout.columns < 1 ? 1 : layout.columns;
    final width =
        ((constraints.maxWidth - layout.horizontalSpacing * (columns - 1)) /
                columns)
            .clamp(0.0, constraints.maxWidth);
    return Wrap(
      spacing: layout.horizontalSpacing,
      runSpacing: layout.verticalSpacing,
      children: [
        for (final child in children) SizedBox(width: width, child: child),
      ],
    );
  },
);

AlignmentGeometry _presentationAlignment(
  skir.PresentationAlignment alignment,
) => switch (alignment.kind) {
  skir.PresentationAlignment_kind.topStartConst =>
    AlignmentDirectional.topStart,
  skir.PresentationAlignment_kind.topCenterConst =>
    AlignmentDirectional.topCenter,
  skir.PresentationAlignment_kind.topEndConst => AlignmentDirectional.topEnd,
  skir.PresentationAlignment_kind.centerStartConst =>
    AlignmentDirectional.centerStart,
  skir.PresentationAlignment_kind.centerConst => AlignmentDirectional.center,
  skir.PresentationAlignment_kind.centerEndConst =>
    AlignmentDirectional.centerEnd,
  skir.PresentationAlignment_kind.bottomStartConst =>
    AlignmentDirectional.bottomStart,
  skir.PresentationAlignment_kind.bottomCenterConst =>
    AlignmentDirectional.bottomCenter,
  skir.PresentationAlignment_kind.bottomEndConst =>
    AlignmentDirectional.bottomEnd,
  _ => throw const PresentationValueFailure(
    "Presentation alignment is unavailable",
  ),
};

double _tabSpacing(double? value, double fallback) {
  if (value == null) return fallback;
  if (!value.isFinite || value < 0) {
    throw const PresentationValueFailure(
      "Tab spacing must be finite and nonnegative",
    );
  }
  return value;
}

class _ConfiguredTab extends HookWidget {
  const _ConfiguredTab({
    required this.tab,
    required this.selected,
    required this.appearance,
    required this.scope,
    required this.onSelected,
  });
  final skir.TabItem tab;
  final bool selected;
  final skir.InputAppearance? appearance;
  final PortablePresentationScope scope;
  final VoidCallback? onSelected;
  @override
  Widget build(BuildContext context) {
    final hovered = useState(false);
    final focus = useFocusNode();
    useListenable(focus);
    final pressed = useState(false);
    return PresentationInteractionScope(
      value: PresentationInteraction(
        hovered: hovered.value,
        focused: focus.hasFocus,
        pressed: pressed.value,
        selected: selected,
        disabled: !scope.enabled,
        readOnly: scope.readOnly,
      ),
      child: Builder(
        builder: (context) {
          try {
            final style = _controlStyle(context, scope, appearance);
            return MouseRegion(
              onEnter: (_) => hovered.value = true,
              onExit: (_) => hovered.value = false,
              child: Listener(
                onPointerDown: (_) => pressed.value = true,
                onPointerUp: (_) => pressed.value = false,
                onPointerCancel: (_) => pressed.value = false,
                child: ToggleChip(
                  label: _actionText(scope, tab.label)!,
                  selected: selected,
                  focusNode: focus,
                  onChanged: onSelected == null ? null : (_) => onSelected!(),
                  color: style.look.shape.fill,
                  labelStyle: _nativeAppearanceTextStyle(
                    scope,
                    appearance,
                    style,
                  ),
                  padding: style.padding,
                  icon: tab.icon == null
                      ? null
                      : IconTheme.merge(
                          data: IconThemeData(
                            size: style.iconSize,
                            color: style.iconColor,
                          ),
                          child: PortablePresentationNodeRenderer(
                            node: tab.icon!,
                            scope: scope,
                          ),
                        ),
                ),
              ),
            );
          } on PresentationValueFailure catch (failure) {
            return _diagnostic(failure.message);
          }
        },
      ),
    );
  }
}

Widget _renderDivider(
  BuildContext context,
  skir.DividerAppearance appearance,
  PortablePresentationScope scope,
) => Divider(
  color: _color(context, scope, appearance.color),
  thickness: _displayDimension(scope, appearance.thickness, positive: true),
  height: _displayDimension(scope, appearance.space),
  indent: _displayDimension(scope, appearance.indent),
  endIndent: _displayDimension(scope, appearance.endIndent),
);

extension on skir.AxisChild {
  skir.PresentationNode? get shown => switch (this) {
    skir.AxisChild_fixedWrapper(:final value) => value,
    skir.AxisChild_flexibleWrapper(:final value) => value.child,
    _ => null,
  };
}

extension on skir.PresentationNode {
  bool get isRemainder => switch (element) {
    skir.PresentationElement_remainingFieldsWrapper() => true,
    _ => false,
  };

  bool get isFieldRow => switch (element) {
    skir.PresentationElement_childrenWrapper(
      value: skir.ChildrenElement_rowWrapper(:final value),
    ) =>
      value.children.any((child) => child.shown?.holdsFields ?? false),
    _ => false,
  };

  /// What is inside a layout around one single thing, which looks the same as
  /// that thing alone.
  skir.PresentationNode get sole => switch (element) {
    skir.PresentationElement_childrenWrapper(
      value: skir.ChildrenElement_rowWrapper(:final value) ||
          skir.ChildrenElement_columnWrapper(:final value),
    )
        when header == null && value.children.length == 1 =>
      value.children.single.shown?.sole ?? this,
    _ => this,
  };

  /// Whether a person fills something in here.
  bool get holdsFields =>
      boundControl != null ||
      isRemainder ||
      switch (element) {
        skir.PresentationElement_childrenWrapper(
          value: skir.ChildrenElement_rowWrapper(:final value) ||
              skir.ChildrenElement_columnWrapper(:final value),
        ) =>
          value.children.any((child) => child.shown?.holdsFields ?? false),
        _ => false,
      };
}

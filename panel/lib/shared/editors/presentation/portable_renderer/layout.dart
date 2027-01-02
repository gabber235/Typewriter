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

/// Fields beside each other, such as the sides of a box. Where they get too
/// narrow to read, such as with large text, they share more lines of the same
/// length.
class _FieldsBeside extends StatelessWidget {
  const _FieldsBeside({
    required this.gap,
    required this.line,
    required this.children,
  });

  final double gap;
  final Widget Function(List<Widget> fields) line;
  final List<Widget> children;

  /// What a field needs for its mark and a short value, before text grows.
  static const _least = 40.0;

  @override
  Widget build(BuildContext context) {
    final least = MediaQuery.textScalerOf(context).scale(_least);
    return RoomBuilder(
      of: (constraints) =>
          [
            for (var beside = children.length; beside > 1; beside--)
              if (children.length % beside == 0 &&
                  beside * (least + gap) - gap <= constraints.maxWidth)
                beside,
          ].firstOrNull ??
          1,
      builder: (context, beside) => beside == children.length
          ? line(children)
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: gap,
              children: [
                for (final fields in children.slices(beside)) line(fields),
              ],
            ),
    );
  }
}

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
      final steps = <Widget>[];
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
        steps.add(rendered);
        children.add(
          forwardsViewport && child is skir.AxisChild_fixedWrapper
              ? Expanded(child: rendered)
              : rendered,
        );
      }
      final stretch = switch (element.layout.crossAxisAlignment) {
        skir.CrossAxisAlignment.stretch => true,
        skir.CrossAxisAlignment.start => false,
        _ => null,
      };
      // A card has its own room to give, and cuts off what does not fit.
      if (vertical &&
          !fillAvailableSpace &&
          fixedChildMaximumHeight == null &&
          ResourceRoom.maybeOf(context) == null &&
          stretch != null &&
          element.children.every((it) => it is skir.AxisChild_fixedWrapper)) {
        return StepColumn(
          gap: gap,
          joined: element.layout.joined,
          stretch: stretch,
          children: steps,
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
      final fields =
          ResourceRoom.maybeOf(context) == null &&
          element.children.every((it) => it.shown?.holdsFields ?? false);
      if (!fields || steps.length < 2) {
        return _row(layout: element.layout, children: children);
      }
      return _FieldsBeside(
        gap: gap,
        line: (fields) =>
            _row(layout: element.layout, spacing: gap, children: fields),
        children: steps,
      );
    }

    if (!vertical || element.children.length != 1) return buildAxis(null);
    return RoomBuilder(
      of: (constraints) =>
          constraints.hasBoundedHeight ? constraints.maxHeight : null,
      builder: (context, height) => buildAxis(height),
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
              path: source.path.item(
                row.id,
                row.mapValue ? skir.PathSegment.mapValue : null,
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
    return Block(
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

/// Pages of which one shows at a time. The others stay as a person left them,
/// what is wrong there shows on their tab, and going to a place there opens it.
final class _AuthoredTabs extends HookWidget {
  const _AuthoredTabs({required this.tabs, required this.scope});

  final skir.TabsLayout tabs;
  final PortablePresentationScope scope;

  @override
  Widget build(BuildContext context) {
    final place = TabsPlace.maybeOf(context);
    final owner = useMemoized(Object.new);
    final chosen = useRef<String?>(null);
    final opened = useState(0);
    final ids = useRef(<String, Object>{}).value;
    useEffect(
      () =>
          () => place?.leave(owner),
      [place, owner],
    );

    final shown = <skir.TabItem>[];
    for (final tab in tabs.tabs) {
      switch (_boolean(scope, tab.visibleIf, fallback: true)) {
        case _ResolvedValue(:final value):
          if (value) shown.add(tab);
        case _ResolvedFailure(:final message):
          return _diagnostic(message);
      }
    }
    if (shown.isEmpty) return const SizedBox.shrink();
    bool has(String? id) => shown.any((tab) => tab.tabId == id);
    final selected = [
      chosen.value,
      place?.last,
      tabs.initiallySelectedTabId,
      shown.first.tabId,
    ].firstWhere(has)!;
    // Where a person came in stays, whatever is opened elsewhere later.
    if (!has(chosen.value)) chosen.value = selected;
    void open(String id) {
      chosen.value = id;
      place?.last = id;
      opened.value++;
    }

    final tree = PortableDiagnosticScope.treeOf(context);
    final List<TabEntry> entries;
    try {
      entries = [
        for (final tab in shown)
          () {
            final summary = PortableDiagnosticScope.summaryOf(
              context,
              ids.putIfAbsent(tab.tabId, Object.new),
            );
            return TabEntry(
              id: tab.tabId,
              label: _actionText(scope, tab.label)!,
              problems: summary.direct.length + summary.descendantCount,
              severe: summary.highestSeverity == skir.DiagnosticSeverity.error,
              icon: switch (tab.icon) {
                null => null,
                // It may stand somewhere else than what is shown below it.
                final icon => PortableDiagnosticScope(
                  tree: tree,
                  placement: const PortableDiagnosticPlacement(),
                  child: PortablePresentationNodeRenderer(
                    node: icon,
                    scope: scope,
                  ),
                ),
              },
            );
          }(),
      ];
    } on PresentationValueFailure catch (failure) {
      return _diagnostic(failure.message);
    }
    // One page needs no tabs.
    final needed = shown.length > 1;
    place?.show(
      owner,
      needed ? (tabs: entries, selected: selected, onSelected: open) : null,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (place == null && needed) ...[
          TabStrip(tabs: entries, selected: selected, onSelected: open),
          SizedBox(height: context.spacing.space3),
        ],
        for (final tab in shown)
          _TabPage(
            key: ValueKey(tab.tabId),
            id: ids[tab.tabId]!,
            open: tab.tabId == selected,
            onOpen: () => open(tab.tabId),
            child: PortablePresentationNodeRenderer(
              node: tab.child,
              scope: scope,
            ),
          ),
      ],
    );
  }
}

class _TabPage extends HookWidget {
  const _TabPage({
    required this.id,
    required this.open,
    required this.onOpen,
    required this.child,
    super.key,
  });

  final Object id;
  final bool open;
  final VoidCallback onOpen;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final arrival = useAnimationController(
      duration: context.motion(const Duration(milliseconds: 220)),
      initialValue: 1,
    );
    final wasOpen = usePrevious(open) ?? open;
    useEffect(() {
      if (open && !wasOpen) unawaited(arrival.forward(from: 0));
      return null;
    }, [open]);
    final eased = arrival.drive(CurveTween(curve: Curves.easeOutCubic));
    return Offstage(
      offstage: !open,
      child: TickerMode(
        enabled: open,
        child: ExcludeFocus(
          excluding: !open,
          child: FadeTransition(
            opacity: eased,
            child: MatrixTransition(
              animation: eased,
              onTransform: (shown) =>
                  Matrix4.translationValues(0, 10 * (1 - shown), 0),
              child: RevealingFold(
                folded: !open,
                onOpen: onOpen,
                child: PortableDiagnosticAnchor(
                  id: id,
                  node: const PortableDiagnosticNode(
                    kind: PortableDiagnosticNodeKind.header,
                  ),
                  builder: (context, _, _) => TabsInPlace(child: child),
                ),
              ),
            ),
          ),
        ),
      ),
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

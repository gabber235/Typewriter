part of "../portable_presentation_renderer.dart";

extension _PortableLinkInputRendering on PortablePresentationNodeRenderer {
  Widget _renderLinkInput(
    BuildContext context,
    skir.LinkControl control,
    PortablePresentationScope childScope, {
    Widget Function(_ScopedCollectionHeader, Widget)? headerBuilder,
  }) {
    final location = childScope.location(control.control.binding);
    final catalog = childScope.catalog;
    if (location == null || catalog == null) {
      return _diagnostic("The link control binding is unavailable");
    }
    final value = childScope.read(control.control.binding);
    final items = value?.authoredItems?.toList(growable: false);
    var selectedRows = const <skir.ResourceId, _AuthoredCollectionRow>{};
    if (control.sourceId case final sourceId?) {
      final collection = _authoredCollection(
        sourceId,
        childScope,
        among: {
          for (final link in items?.map((item) => item.value) ?? [?value])
            ?link.authoredLink?.target.resource,
        },
      );
      if (collection.problem != null) {
        return _diagnostic(collection.problem!);
      }
      selectedRows = {
        for (final row in collection.rows)
          if (row.selectable) row.resource: row,
      };
    }
    if (items == null) {
      return PortableResourcesInteractionScope.wrapLinkField(
        context,
        childScope,
        location,
        _AuthoredLinkValueInput(
          key: ValueKey("${node.nodeId}.link"),
          control: control,
          owner: node,
          scope: childScope,
          reference: control.control.binding,
          location: location,
          selectedRows: selectedRows,
        ),
      );
    }
    final rowControl =
        (control.toMutable()
              ..control = (control.control.toMutable()..prefix = null)
                  .toFrozen())
            .toFrozen();
    return PortableResourcesInteractionScope.wrapLinkField(
      context,
      childScope,
      location,
      collectionWithFocus(
        scope: childScope,
        reference: control.control.binding,
        removalKind: _CollectionRemovalKind.none,
        renderedOrder: [for (final item in items) item.id],
        sourceHeader: node.header == null
            ? null
            : _ScopedCollectionHeader(header: node.header, scope: childScope),
        fallbackHeader: () => (_generatedEntryHeader(
          childScope.associationFor(control.control).label ??
              "Linked resources",
        ).toMutable()..initiallyExpanded = true).toFrozen(),
        allowAdd: true,
        content: control.content,
        addLabel: "Add link",
        addIcon: Icons.add_link,
        add: (context) => unawaited(
          _addSequenceItem(
            context: context,
            control: control.control,
            linkControl: control,
            collection: location,
            childScope: childScope,
          ),
        ),
        headerBuilder: headerBuilder,
        buildBody: (context) {
          late final CollectionSequence sequence;
          sequence = CollectionSequence(
            spacing: _collectionSpacing(context, control.appearance),
            scope: childScope,
            collection: control.control.binding,
            items: items,
            allowReorder: control.allowReorder,
            entryBuilder: (context, item, index) {
              final reference = skir.BindingRef(
                bindingId: control.control.binding.bindingId,
                path: control.control.binding.path.item(item.id),
              );
              final itemLocation = skir.ValueLocation(
                resource: location.resource,
                path: location.path.item(item.id),
              );
              return directLinkEntry(
                item: item,
                last: index == items.length - 1,
                reference: reference,
                location: itemLocation,
                scope: childScope,
                owner: node,
                control: rowControl,
                selectedRows: selectedRows,
                fallbackHeader: () => _generatedEntryHeader(
                  childScope.summaryOf(item.value) ?? "Link ${index + 1}",
                ),
                movementControls: [
                  if (control.allowReorder)
                    _SuppliedHeaderControl(
                      command: _CollectionCommand.reorder(
                        childScope.diagnosticTarget(reference),
                      ),
                      build: (context) => sequence.handle(
                        context,
                        index,
                        childScope,
                        label: "Reorder linked resource ${index + 1}",
                        icon: _operationGlyph(
                          control.content?.reorderIcon,
                          childScope,
                          const Icon(Icons.drag_indicator_rounded, size: 18),
                        ),
                      ),
                    ),
                ],
              );
            },
          );
          return _controlFrame(
            control.control,
            control.inputAppearance == null
                ? childScope
                : childScope.withAppearance(control.inputAppearance!),
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (items.isEmpty)
                  _collectionEmpty(context, childScope, control.content),
                sequence,
              ],
            ),
            renderPrefix: true,
          );
        },
      ),
    );
  }
}

extension _DirectLinkCollectionRow on PortablePresentationNodeRenderer {
  Widget directLinkEntry({
    required skir.ListItem item,
    required bool last,
    required skir.BindingRef reference,
    required skir.ValueLocation location,
    required PortablePresentationScope scope,
    required skir.PresentationNode owner,
    required skir.LinkControl control,
    required Map<skir.ResourceId, _AuthoredCollectionRow> selectedRows,
    required List<_SuppliedHeaderControl> movementControls,
    required skir.PresentationHeader Function() fallbackHeader,
  }) {
    final address = scope.authoredAliases.resolve(reference);
    if (address == null) return _diagnostic("The linked item is unavailable");
    return _MountedCollectionRow(
      key: ValueKey(item.id.value),
      row: item.id,
      builder: (context, row) {
        final link = scope.read(reference)?.authoredLink;
        final linked = _LinkedResource(
          control: control,
          scope: scope,
          target: link?.target,
          targetScope: selectedRows[link?.target.resource]?.scope,
          focusNode: row.recoveryFocus,
          enabled: scope.canExecuteAction,
          onChoose: () => runDirectLinkChange(
            context: context,
            scope: scope,
            control: control,
            location: location,
          ),
        );
        final clear = link == null
            ? null
            : directLinkClearControl(
                row: row,
                scope: scope,
                control: control,
                reference: reference,
                occurrence: skir.LinkOccurrence(
                  id: skir.LinkOccurrenceId(
                    endpoint: link.endpoint,
                    location: location,
                  ),
                  source: location.resource,
                  target: link.target,
                ),
              );
        return _CollectionEntry(
          editor: _CollectionEditorContinuation(
            owner: address,
            scope: scope,
            layout: CollectionEntryLayout.inline,
            render: (context, _) => linked,
          ),
          controls: [...movementControls, ?clear],
          generatedHeader: fallbackHeader,
          initiallyNeedsRepair: false,
          scope: scope,
          owner: owner,
          last: last,
          appearance: control.appearance,
        );
      },
    );
  }
}

extension CollectionLinkOperations on PortablePresentationScope {
  /// Disconnects both relation ends through the host and retains operation feedback.
  /// A source collection occurrence is removed by the relation transaction.
  Future<void> clearLinkedOccurrence({
    required skir.BindingRef reference,
    required skir.LinkOccurrence occurrence,
    VoidCallback? onApplied,
  }) async {
    final linkHost = switch (host) {
      final PortableLinkHost value => value,
      _ => null,
    };
    if (!canExecuteAction || linkHost == null) return;
    final address = diagnosticTarget(reference);
    await operations.run(
      key: PortableOperationKey.write(address),
      input: PortableDiagnosticObservation(
        target: address,
        value: read(reference),
      ),
      onApplied: onApplied,
      operation: () => linkHost.disconnectLink(occurrence, context: invocation),
    );
  }
}

extension _DirectLinkCollectionOperations on PortablePresentationNodeRenderer {
  void runDirectLinkChange({
    required BuildContext context,
    required PortablePresentationScope scope,
    required skir.LinkControl control,
    required skir.ValueLocation location,
  }) {
    _CollectionInteractionScope.invalidateAncestors(context);
    unawaited(
      _chooseLink(
        context: context,
        scope: scope,
        control: control,
        location: location,
      ),
    );
  }

  _SuppliedHeaderControl directLinkClearControl({
    required _CollectionRowBinding row,
    required PortablePresentationScope scope,
    required skir.LinkControl control,
    required skir.BindingRef reference,
    required skir.LinkOccurrence occurrence,
  }) => _SuppliedHeaderControl(
    command: _CollectionCommand.disconnect(occurrence),
    build: (context) => _operationAppearance(
      control.content,
      scope,
      (size) => Button.icon(
        size: size,
        color: context.colors.danger,
        hold: const ButtonHold.light("You can undo this."),
        label: _operationText(
          scope,
          control.content?.operationTooltip ?? control.content?.unlinkLabel,
          "Remove link",
        ),
        onPressed: scope.canExecuteAction && scope.host is PortableLinkHost
            ? () => runCollectionClear(
                row: row,
                scope: scope,
                reference: reference,
                occurrence: occurrence,
              )
            : null,
        icon: _operationGlyph(
          control.content?.unlinkIcon,
          scope,
          const Icon(Icons.close_rounded),
        ),
      ),
    ),
  );
}

final class _AuthoredLinkValueInput extends StatelessWidget {
  const _AuthoredLinkValueInput({
    required this.control,
    required this.owner,
    required this.scope,
    required this.reference,
    required this.location,
    required this.selectedRows,
    super.key,
  });

  final skir.LinkControl control;
  final skir.PresentationNode owner;
  final PortablePresentationScope scope;
  final skir.BindingRef reference;
  final skir.ValueLocation location;
  final Map<skir.ResourceId, _AuthoredCollectionRow> selectedRows;

  @override
  Widget build(BuildContext context) {
    final link = scope.read(reference)?.authoredLink;
    final enabled = scope.enabled && !scope.readOnly;
    final content = _LinkedResource(
      control: control,
      scope: scope,
      target: link?.target,
      targetScope: selectedRows[link?.target.resource]?.scope,
      enabled: enabled,
      onChoose: () => _chooseLink(
        context: context,
        scope: scope,
        control: control,
        location: location,
      ),
      // The row a link stands in takes the whole of it away.
      onClear: link == null || _CollectionInlineEditor.contains(context)
          ? null
          : () => unawaited(
              scope.clearLinkedOccurrence(
                reference: reference,
                occurrence: skir.LinkOccurrence(
                  id: skir.LinkOccurrenceId(
                    endpoint: link.endpoint,
                    location: location,
                  ),
                  source: location.resource,
                  target: link.target,
                ),
              ),
            ),
    );
    final appearance = control.appearance;
    return _controlFrame(
      control.control,
      control.inputAppearance == null
          ? scope
          : scope.withAppearance(control.inputAppearance!),
      // The look of an item is for the link, not for the name above it.
      appearance == null || _CollectionInlineEditor.contains(context)
          ? content
          : _collectionSurface(
              context,
              appearance,
              scope,
              owner,
              Padding(
                padding: appearance.itemPadding == null
                    ? EdgeInsets.zero
                    : _presentationInsets(appearance.itemPadding),
                child: content,
              ),
            ),
    );
  }
}

/// What a link points at, on one line: pressing it chooses something else, and
/// the button at its end goes there.
final class _LinkedResource extends StatelessWidget {
  const _LinkedResource({
    required this.control,
    required this.scope,
    required this.target,
    required this.targetScope,
    required this.enabled,
    required this.onChoose,
    this.onClear,
    this.focusNode,
  });

  final skir.LinkControl control;
  final PortablePresentationScope scope;

  /// Null while nothing is linked.
  final skir.LinkTarget? target;

  /// The scope [target] has in the collection it was chosen from, when it was.
  final PortablePresentationScope? targetScope;
  final bool enabled;
  final VoidCallback onChoose;
  final VoidCallback? onClear;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final style = _controlStyle(context, scope, control.inputAppearance);
    final target = this.target;
    final open = scope.openResource;
    final radius =
        style.look.shape.radius ?? BorderRadius.circular(Well.radius);
    return Well(
      enabled: enabled,
      reacts: enabled,
      fill: style.look.shape.fill,
      side: style.look.shape.side,
      borderRadius: radius,
      child: Row(
        children: [
          Expanded(
            child: Pressable(
              focusNode: focusNode,
              radius: radius.topLeft.x,
              tooltip: _operationText(
                scope,
                control.content?.operationTooltip ??
                    control.content?.chooseLabel,
                target == null ? "Choose what to link" : "Link something else",
              ),
              onPressed: enabled ? onChoose : null,
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: controlHeight),
                child: Padding(
                  padding:
                      style.padding ??
                      EdgeInsets.symmetric(horizontal: context.spacing.space3),
                  child: DefaultTextStyle.merge(
                    style: style.valueStyle,
                    child: target == null
                        ? _nothing(context, style)
                        : _linked(context, target, style),
                  ),
                ),
              ),
            ),
          ),
          ?_entrySuffix(control.inputContent, scope),
          if (target != null && open != null)
            Button.icon(
              size: ButtonSize.small,
              label: "Go to it",
              onPressed: () => open(target.resource),
              icon: const Icon(Icons.arrow_outward_rounded),
            ),
          if (onClear case final onClear?)
            _operationAppearance(
              control.content,
              scope,
              (size) => Button.icon(
                size: size,
                label: _operationText(
                  scope,
                  control.content?.operationTooltip ??
                      control.content?.unlinkLabel,
                  "Remove link",
                ),
                onPressed: enabled ? onClear : null,
                icon: _operationGlyph(
                  control.content?.unlinkIcon,
                  scope,
                  const Icon(Icons.close_rounded),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _nothing(BuildContext context, _PortableControlStyle style) => _line(
    context,
    icon: _leading(context, style) ?? const Icon(Icons.add_link_rounded),
    label: Text(
      _entryPlaceholder(control.inputContent, scope) ??
          _operationText(scope, control.content?.emptyText, "Nothing linked"),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    ),
    color: Surface.secondaryForegroundOf(context),
  );

  /// A link into a use of a book also tells which inlet it goes in through.
  Widget _linked(
    BuildContext context,
    skir.LinkTarget target,
    _PortableControlStyle style,
  ) => switch (target.inlet) {
    null => _named(context, target.resource, style),
    final inlet => Row(
      spacing: context.spacing.space2,
      children: [
        Expanded(child: _named(context, target.resource, style)),
        Icon(
          Icons.login_rounded,
          size: 16,
          color: Surface.secondaryForegroundOf(context),
        ),
        Expanded(child: _named(context, inlet, style)),
      ],
    ),
  };

  Widget _named(
    BuildContext context,
    skir.ResourceId target,
    _PortableControlStyle style,
  ) => _ResourceReferenceAppearance(
    resource: target,
    scope: targetScope ?? scope,
    role: skir.PresentationRole.referencePreview,
    render: (node, targetScope, _) =>
        PortablePresentationNodeRenderer(node: node, scope: targetScope),
    fallback: (appearance, problem) => switch (appearance) {
      final known? when problem == null => _line(
        context,
        icon: IconTheme.merge(
          data: IconThemeData(color: known.accentColor),
          child: _leading(context, style) ?? ResourceIcon(icon: known.icon),
        ),
        label: Text(known.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      _ => _MissingLinkTarget(problem: problem),
    },
  );

  /// The icon the field asks for, which is not the plain one of every link.
  Widget? _leading(BuildContext context, _PortableControlStyle style) =>
      control.inputContent?.leading == null
      ? null
      : _entryLeading(
          context,
          control.control,
          control.inputContent,
          scope,
          style,
          null,
        );

  Widget _line(
    BuildContext context, {
    required Widget icon,
    required Widget label,
    Color? color,
  }) => IconTheme.merge(
    data: IconThemeData(size: 18, color: color),
    child: DefaultTextStyle.merge(
      style: DefaultTextStyle.of(context).style.copyWith(color: color),
      child: Row(
        spacing: context.spacing.space2,
        children: [
          if (control.inputContent?.leading != skir.InputAdornment.none) icon,
          Expanded(child: label),
        ],
      ),
    ),
  );
}

/// Stands in for a link whose target cannot be shown, such as a resource that
/// no longer exists, instead of its raw identity.
final class _MissingLinkTarget extends StatelessWidget {
  const _MissingLinkTarget({this.problem});

  /// Why the target cannot render, when known.
  final String? problem;

  @override
  Widget build(BuildContext context) {
    final color = context.colors.contentDanger;
    return Row(
      spacing: context.spacing.space1,
      children: [
        Icon(
          problem == null ? Icons.link_off : Icons.error_outline,
          size: 16,
          color: color,
        ),
        Flexible(
          child: Text(
            problem ?? "This no longer exists",
            overflow: TextOverflow.ellipsis,
            style: DefaultTextStyle.of(context).style.copyWith(color: color),
          ),
        ),
      ],
    );
  }
}

/// The editor of a link that no presentation says more about.
skir.LinkControl _plainLink(skir.BoundControl control) => skir.LinkControl(
  control: control,
  appearance: null,
  content: null,
  inputAppearance: null,
  inputContent: null,
  popup: null,
  allowReorder: true,
  candidatePolicy: null,
  rejectionDisplay: skir.LinkRejectionDisplay.disabled,
  sourceId: null,
);

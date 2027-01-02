part of "../portable_presentation_renderer.dart";

extension _PortableCollectionInputRendering
    on PortablePresentationNodeRenderer {
  Widget _renderListInput(
    BuildContext context,
    skir.ListControl control,
    PortablePresentationScope childScope, {
    Widget Function(_ScopedCollectionHeader, Widget)? headerBuilder,
  }) => _renderSequenceInput(
    context: context,
    control: control.control,
    itemPresentation: control.itemPresentation,
    itemBinding: control.itemBinding,
    indexBinding: control.indexBinding,
    allowAdd: control.allowAdd,
    allowRemove: control.allowRemove,
    allowReorder: control.allowReorder,
    childScope: childScope,
    appearance: control.appearance,
    content: control.content,
    headerBuilder: headerBuilder,
  );

  Widget _renderSetInput(
    BuildContext context,
    skir.SetControl control,
    PortablePresentationScope childScope, {
    Widget Function(_ScopedCollectionHeader, Widget)? headerBuilder,
  }) => _renderSequenceInput(
    context: context,
    control: control.control,
    itemPresentation: control.itemPresentation,
    itemBinding: control.itemBinding,
    indexBinding: null,
    allowAdd: control.allowAdd,
    allowRemove: control.allowRemove,
    allowReorder: false,
    childScope: childScope,
    appearance: control.appearance,
    content: control.content,
    headerBuilder: headerBuilder,
  );

  Widget _renderSequenceInput({
    required BuildContext context,
    required skir.BoundControl control,
    required skir.PresentationNode? itemPresentation,
    required skir.BindingDeclaration itemBinding,
    required skir.BindingDeclaration? indexBinding,
    required bool allowAdd,
    required bool allowRemove,
    required bool allowReorder,
    required PortablePresentationScope childScope,
    required skir.CollectionAppearance? appearance,
    required skir.CollectionContent? content,
    Widget Function(_ScopedCollectionHeader, Widget)? headerBuilder,
  }) {
    final current = childScope.read(control.binding);
    final items =
        current?.authoredItems?.toList() ??
        (current?.authoredPayload == skir.DataValue.unfilled
            ? <skir.ListItem>[]
            : null);
    final collection = childScope.location(control.binding);
    if (items == null || collection == null) {
      return _diagnostic("The collection binding is unavailable");
    }
    final linkControl = switch (itemPresentation?.element) {
      skir.PresentationElement_linkInputWrapper(:final value) => value,
      _ => null,
    };
    void addItem(BuildContext context) => unawaited(
      _addSequenceItem(
        context: context,
        control: control,
        linkControl: linkControl,
        collection: collection,
        childScope: childScope,
      ),
    );
    final rendered = collectionWithFocus(
      sourceScope: childScope,
      mutationScope: childScope,
      reference: control.binding,
      removalKind: _CollectionRemovalKind.listItem,
      renderedOrder: [for (final item in items) item.id],
      sourceHeader: _ScopedCollectionHeader(
        scope: childScope,
        header: node.header,
      ),
      fallbackHeader: () => _generatedCollectionHeader(
        childScope.associationFor(control).label ?? "Items",
      ),
      allowAdd: allowAdd,
      content: content,
      addLabel: linkControl == null ? "Add item" : "Add link",
      addIcon: linkControl == null ? Icons.add : Icons.add_link,
      add: addItem,
      ways: {
        skir.AdditionWay.plain: addItem,
        ..._waysToLink(
          control.binding,
          linkControl,
          collection: collection,
          scope: childScope,
        ),
      },
      headerBuilder: headerBuilder,
      buildBody: (context) {
        late final CollectionSequence sequence;
        sequence = CollectionSequence(
          scope: childScope,
          collection: control.binding,
          items: items,
          allowReorder: allowReorder,
          entryBuilder: (context, item, index) {
            final reference = skir.BindingRef(
              bindingId: control.binding.bindingId,
              path: control.binding.path.item(item.id),
            );
            var itemScope = childScope.withBinding(reference, itemBinding);
            if (itemScope == null) {
              return _diagnostic(
                "Collection item ${item.id.value} is unavailable",
              );
            }
            if (indexBinding != null) {
              itemScope = itemScope.declare(
                indexBinding,
                skir.DataValue.wrapInteger(index.toString()),
              );
            }
            final editor = prepareListChild(
              itemPresentation,
              itemBinding.id,
              itemScope,
            );
            return collectionRowWithFocus(
              id: item.id,
              editor: editor,
              scope: childScope,
              owner: node,
              last: index == items.length - 1,
              generatedHeader: () => _generatedEntryHeader(
                childScope.toldOf(item.value).kind ?? "Item ${index + 1}",
              ),
              inside: childScope.toldOf(item.value).inside,
              initiallyNeedsRepair:
                  item.value.authoredPayload == skir.DataValue.unfilled,
              controls: [
                if (allowReorder)
                  _SuppliedHeaderControl(
                    command: switch (childScope.collectionCommandTarget(
                      reference,
                    )) {
                      final target? => _CollectionCommand.reorder(target),
                      null => null,
                    },
                    build: (context) => sequence.handle(
                      context,
                      index,
                      editor.scope,
                      icon: _operationGlyph(
                        content?.reorderIcon,
                        childScope,
                        const Icon(Icons.drag_indicator_rounded, size: 18),
                      ),
                    ),
                  ),
              ],
              permittedRemove: allowRemove
                  ? skir.EditorAction.wrapLocal(
                      skir.LocalEditorAction.createRemoveListItem(
                        target: control.binding,
                        item: item.id,
                      ),
                    )
                  : null,
              appearance: appearance,
              content: content,
            );
          },
        );
        return _decorateCollection(
          control,
          childScope,
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (items.isEmpty) _collectionEmpty(context, childScope, content),
              sequence,
            ],
          ),
        );
      },
    );
    return linkControl == null && !_linksItems(childScope, control.binding)
        ? rendered
        : PortableResourcesInteractionScope.wrapLinkField(
            context,
            childScope,
            collection,
            rendered,
          );
  }

  /// Whether each item of the collection at [binding] holds a link, so dropped
  /// resources can be linked into it.
  bool _linksItems(PortablePresentationScope scope, skir.BindingRef binding) =>
      _linkInItemsOf(binding, scope) != null;

  /// Where each item of the collection at [binding] holds its one link.
  skir.ValuePath? _linkInItemsOf(
    skir.BindingRef binding,
    PortablePresentationScope scope,
  ) {
    final catalog = scope.catalog;
    return catalog?.onlyReferenceIn(
      catalog.collectionItemType(scope.expectedType(binding)),
    );
  }

  /// How an item that links can be added to the collection at [binding].
  /// [control] edits the link of its items, where a presentation says how.
  Map<skir.AdditionWay, void Function(BuildContext)> _waysToLink(
    skir.BindingRef binding,
    skir.LinkControl? control, {
    required skir.ValueLocation collection,
    required PortablePresentationScope scope,
  }) {
    final Object? host = scope.host;
    final link = _linkInItemsOf(binding, scope);
    if (host is! PortableLinkHost || link == null) return const {};
    // Creating reads the whole page, of which only this outcome shows.
    final creates = scope.answer((
      #creates,
      collection,
    ), () => host.creationInto(collection) != null);
    return {
      skir.AdditionWay.existing: (context) {
        final item = skir.ItemId(value: "panel:${const Uuid().v4()}");
        unawaited(
          _chooseLink(
            context: context,
            scope: scope,
            control: control ?? _plainLink(_generatedControl(binding)),
            location: skir.ValueLocation(
              resource: collection.resource,
              path: collection.path.item(item).followedBy(link),
            ),
          ),
        );
      },
      if (creates)
        skir.AdditionWay.created: (_) {
          if (host.creationInto(collection) case final create?) {
            unawaited(create());
          }
        },
    };
  }

  Future<void> _addSequenceItem({
    required BuildContext context,
    required skir.BoundControl control,
    required skir.LinkControl? linkControl,
    required skir.ValueLocation collection,
    required PortablePresentationScope childScope,
  }) async {
    final item = skir.ItemId(value: "panel:${const Uuid().v4()}");
    final itemLocation = skir.ValueLocation(
      resource: collection.resource,
      path: collection.path.item(item),
    );
    if (linkControl != null) {
      await _chooseLink(
        context: context,
        scope: childScope,
        control: linkControl,
        location: itemLocation,
      );
      return;
    }
    await childScope.addCollectionItem(control.binding);
  }

  Widget _renderMapInput(
    BuildContext context,
    skir.MapControl control,
    PortablePresentationScope childScope, {
    Widget Function(_ScopedCollectionHeader, Widget)? headerBuilder,
  }) {
    final value = childScope.read(control.control.binding)?.authoredPayload;
    final rows = switch (value) {
      skir.DataValue_mapValueWrapper(:final value) => value.rows.toList(),
      _ when value == skir.DataValue.unfilled => <skir.MapRow>[],
      _ => null,
    };
    final collection = childScope.location(control.control.binding);
    if (rows == null || collection == null) {
      return _diagnostic("The map binding is unavailable");
    }
    return collectionWithFocus(
      sourceScope: childScope,
      mutationScope: childScope,
      reference: control.control.binding,
      removalKind: _CollectionRemovalKind.mapRow,
      renderedOrder: [for (final row in rows) row.id],
      sourceHeader: _ScopedCollectionHeader(
        scope: childScope,
        header: node.header,
      ),
      fallbackHeader: () => _generatedCollectionHeader(
        childScope.associationFor(control.control).label ?? "Entries",
      ),
      allowAdd: control.allowAdd,
      content: control.content,
      addLabel: "Add entry",
      addIcon: Icons.add,
      add: (context) => childScope.addMapRow(control.control.binding),
      headerBuilder: headerBuilder,
      buildBody: (context) => _decorateCollection(
        control.control,
        childScope,
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (rows.isEmpty)
              _collectionEmpty(context, childScope, control.content),
            for (final (index, row) in rows.indexed)
              _renderMapRow(
                context,
                control,
                row,
                collection,
                childScope,
                rowIndex: index,
                last: index == rows.length - 1,
              ),
          ],
        ),
      ),
    );
  }

  Widget _renderMapRow(
    BuildContext context,
    skir.MapControl control,
    skir.MapRow row,
    skir.ValueLocation collection,
    PortablePresentationScope childScope, {
    required int rowIndex,
    required bool last,
  }) {
    final path = control.control.binding.path;
    final keyReference = skir.BindingRef(
      bindingId: control.control.binding.bindingId,
      path: path.item(row.id, skir.PathSegment.mapKey),
    );
    final valueReference = skir.BindingRef(
      bindingId: control.control.binding.bindingId,
      path: path.item(row.id, skir.PathSegment.mapValue),
    );
    final keyScope = childScope.withBinding(keyReference, control.keyBinding);
    final valueScope = childScope.withBinding(
      valueReference,
      control.valueBinding,
    );
    if (keyScope == null || valueScope == null) {
      return _diagnostic("Map row ${row.id.value} is unavailable");
    }
    final key = prepareListChild(
      control.keyPresentation,
      control.keyBinding.id,
      keyScope,
    );
    final value = prepareListChild(
      control.valuePresentation,
      control.valueBinding.id,
      valueScope,
    );
    final scalarPair = key.effectiveInline && value.effectiveInline;
    final rowReference = skir.BindingRef(
      bindingId: control.control.binding.bindingId,
      path: path.item(row.id),
    );
    final rowOwner = childScope.authoredAliases.resolve(rowReference);
    if (rowOwner == null) return _diagnostic("The map row is unavailable");
    final editor = _CollectionEditorContinuation(
      owner: rowOwner,
      scope: childScope,
      layout: scalarPair
          ? CollectionEntryLayout.inline
          : CollectionEntryLayout.disclosure,
      render: (context, _) {
        final keyWidget = _mapGuidance(
          childScope,
          control.content?.keyLabel,
          key.renderStandalone(context),
        );
        final valueWidget = _mapGuidance(
          childScope,
          control.content?.valueLabel,
          value.renderStandalone(context),
        );
        return scalarPair
            ? _inlineMapPair(
                context: context,
                keyEditor: keyWidget,
                valueEditor: valueWidget,
              )
            : _structuredMapBody(
                context: context,
                keyEditor: keyWidget,
                valueEditor: valueWidget,
              );
      },
    );
    return collectionRowWithFocus(
      id: row.id,
      editor: editor,
      scope: childScope,
      owner: node,
      last: last,
      generatedHeader: () => _generatedEntryHeader(
        row.key.collectionKeyTitle ??
            childScope.summaryOf(row.key) ??
            "Entry ${rowIndex + 1}",
      ),
      initiallyNeedsRepair:
          row.key.authoredPayload == skir.DataValue.unfilled ||
          row.value.authoredPayload == skir.DataValue.unfilled,
      controls: const [],
      permittedRemove: control.allowRemove
          ? skir.EditorAction.wrapLocal(
              skir.LocalEditorAction.createRemoveMapRow(
                target: control.control.binding,
                row: row.id,
              ),
            )
          : null,
      appearance: control.appearance,
      content: control.content,
    );
  }

  Widget _decorateCollection(
    skir.BoundControl control,
    PortablePresentationScope childScope,
    Widget child,
  ) => _controlFrame(control, childScope, child, renderPrefix: true);
}

String _operationText(
  PortablePresentationScope scope,
  skir.ExpressionNode? value,
  String fallback,
) => value == null
    ? fallback
    : switch (_string(scope, value)) {
        _ResolvedValue(:final value) => value,
        _ResolvedFailure(:final message) => throw PresentationValueFailure(
          message,
        ),
      };
Widget _operationGlyph(
  skir.PresentationNode? node,
  PortablePresentationScope scope,
  Widget fallback,
) => node == null
    ? fallback
    : PortablePresentationNodeRenderer(
        node: node,
        scope: scope.withReadOnly(true),
      );
double _collectionSpacing(
  BuildContext context,
  skir.CollectionAppearance? appearance,
) {
  final value = appearance?.itemSpacing ?? context.spacing.space2;
  if (!value.isFinite || value < 0) {
    throw const PresentationValueFailure(
      "Collection spacing must be finite and nonnegative",
    );
  }
  return value;
}

extension on skir.CollectionAppearance {
  /// Whether its items get a look. Without one they stand on what is around
  /// them: a box without room inside would cut them off at its edges, and one
  /// around a single field would be a box in a box.
  bool get looksItems =>
      itemBackground != null ||
      itemBorder != null ||
      itemPadding != null ||
      itemShadows.isNotEmpty;
}

Widget _collectionSurface(
  BuildContext context,
  skir.CollectionAppearance? appearance,
  PortablePresentationScope scope,
  skir.PresentationNode node,
  Widget child,
) => Block(
  // The rows bring their own room.
  room: EdgeInsets.zero,
  child: appearance == null
      ? child
      : _PresentationSurface(
          style: skir.ContainerLayout(
            child: node,
            backgroundColor: appearance.itemBackground,
            foregroundColor: appearance.itemForeground,
            border: appearance.itemBorder,
            radius: appearance.itemRadius ?? skir.PresentationRadius.none,
            transition: appearance.itemTransition,
            shadows: appearance.itemShadows,
            shape: skir.PresentationContainerShape.rounded,
          ),
          scope: scope,
          diagnostic: _diagnostic,
          child: child,
        ),
);
Widget _collectionEmpty(
  BuildContext context,
  PortablePresentationScope scope,
  skir.CollectionContent? content,
) {
  final said = _operationText(scope, content?.emptyText, "");
  // The heading says already that nothing is there.
  if (content?.empty == null && said.isEmpty) return const SizedBox.shrink();
  return Padding(
    padding: EdgeInsets.only(bottom: context.spacing.space2),
    child: content?.empty == null
        ? Text(
            said,
            style: context.theme.textTheme.bodySmall?.copyWith(
              color: context.colors.contentSecondary,
            ),
          )
        : PortablePresentationNodeRenderer(node: content!.empty!, scope: scope),
  );
}

Widget _mapGuidance(
  PortablePresentationScope scope,
  skir.ExpressionNode? label,
  Widget editor,
) => label == null
    ? editor
    : Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [Text(_operationText(scope, label, "")), editor],
      );

ButtonSize? _operationSize(skir.CollectionContent? content) =>
    switch (content?.operationDensity) {
      skir.ControlDensity.compact => ButtonSize.small,
      skir.ControlDensity.comfortable => ButtonSize.medium,
      _ => null,
    };

Widget _operationAppearance(
  skir.CollectionContent? content,
  PortablePresentationScope scope,
  Widget Function(ButtonSize size) action,
) => _actionAppearance(
  scope,
  null,
  (context, look) => action(_operationSize(content) ?? look.size),
  enabled: scope.enabled && !scope.readOnly,
);

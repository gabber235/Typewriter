part of "../portable_presentation_renderer.dart";

// Commands identify equivalent controls without granting mutation capabilities.
@freezed
sealed class _CollectionCommand with _$CollectionCommand {
  const factory _CollectionCommand.removeList(
    PortableDiagnosticTarget target,
    skir.ItemId item,
  ) = _RemoveListCommand;
  const factory _CollectionCommand.removeMap(
    PortableDiagnosticTarget target,
    skir.ItemId row,
  ) = _RemoveMapCommand;
  const factory _CollectionCommand.reorder(PortableDiagnosticTarget item) =
      _ReorderCommand;
  const factory _CollectionCommand.disconnect(skir.LinkOccurrence occurrence) =
      _DisconnectCommand;
}

@freezed
abstract class _ScopedHeaderDeclaration with _$ScopedHeaderDeclaration {
  const factory _ScopedHeaderDeclaration({
    required skir.HeaderItem item,
    required PortablePresentationScope scope,
  }) = __ScopedHeaderDeclaration;
}

@freezed
abstract class _SuppliedHeaderControl with _$SuppliedHeaderControl {
  const factory _SuppliedHeaderControl({
    required WidgetBuilder build,
    _CollectionCommand? command,

    /// Whether it stands before the title.
    @Default(false) bool leads,

    /// Whether it tells that the collection holds nothing.
    @Default(false) bool saysEmpty,
  }) = __SuppliedHeaderControl;
}

extension _CollectionRemovalCommand on PortablePresentationScope {
  // A resolved alias proves a bound target even without a resource location.
  // Relation mutation still requires a concrete link occurrence location.
  PortableDiagnosticTarget? collectionCommandTarget(skir.BindingRef reference) {
    final located = location(reference);
    if (located != null) return PortableDiagnosticTarget.value(located);
    final source = sourceReference(reference);
    final owner = authoredAliases.resolve(reference);
    if (source == null || owner == null) return null;
    return PortableDiagnosticTarget.binding(source);
  }

  _CollectionCommand? collectionRemovalCommand(skir.EditorAction action) =>
      switch (action) {
        skir.EditorAction_localWrapper(:final value) => switch (value) {
          skir.LocalEditorAction_removeListItemWrapper(:final value) =>
            switch (collectionCommandTarget(value.target)) {
              final target? => _CollectionCommand.removeList(
                target,
                value.item,
              ),
              null => null,
            },
          skir.LocalEditorAction_removeMapRowWrapper(:final value) =>
            switch (collectionCommandTarget(value.target)) {
              final target? => _CollectionCommand.removeMap(target, value.row),
              null => null,
            },
          _ => null,
        },
        _ => null,
      };
}

extension _HeaderCommandIdentity on _ScopedHeaderDeclaration {
  _CollectionCommand? get command => switch (item) {
    skir.HeaderItem_buttonWrapper(:final value) =>
      scope.collectionRemovalCommand(value.action),
    skir.HeaderItem_reorderHandleWrapper(:final value) => switch (scope
        .collectionCommandTarget(value.source)) {
      final target? => _CollectionCommand.reorder(target),
      null => null,
    },
    _ => null,
  };
}

/// Removes supplied controls only when raw authored declarations prove the
/// same command, including hidden declarations. Add has no inferred equivalent,
/// and disconnect remains distinct from removing the containing list item.
List<_SuppliedHeaderControl> _remainingCollectionControls(
  List<_ScopedHeaderDeclaration> raw,
  List<_SuppliedHeaderControl> supplied,
) {
  final declared = raw
      .map((declaration) => declaration.command)
      .nonNulls
      .toSet();
  return [
    for (final control in supplied)
      if (control.command == null || !declared.contains(control.command))
        control,
  ];
}

// The caller supplies a fallback header factory.
// Authored headers still render at their original scoped position.
class _CollectionEntry extends StatelessWidget {
  const _CollectionEntry({
    required this.editor,
    required this.controls,
    required this.generatedHeader,
    required this.initiallyNeedsRepair,
    required this.scope,
    required this.owner,
    required this.last,
    this.appearance,
    this.inside,
  });

  /// Nothing comes below the last one, so it keeps nothing apart.
  final bool last;

  /// What is in the item, in a few words, for while it is folded.
  final String? inside;
  final _CollectionEditorContinuation editor;
  final List<_SuppliedHeaderControl> controls;
  final skir.PresentationHeader Function() generatedHeader;
  final bool initiallyNeedsRepair;
  final PortablePresentationScope scope;
  final skir.PresentationNode owner;
  final skir.CollectionAppearance? appearance;

  @override
  Widget build(BuildContext context) {
    final child = switch (editor.layout) {
      CollectionEntryLayout.inline => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final item in controls)
            if (item.command is _ReorderCommand)
              FirstLine(child: item.build(context)),
          Expanded(
            child: _CollectionInlineEditor(
              child: editor.renderStandalone(context),
            ),
          ),
          for (final item in controls)
            if (item.command is! _ReorderCommand)
              FirstLine(child: item.build(context)),
        ],
      ),
      CollectionEntryLayout.sourceHeader => editor.renderInCollection(
        context,
        (header, body) => _headerWithCollectionOperations(
          header,
          body,
          controls,
          fallbackHeader: generatedHeader,
          inside: inside,
          initiallyNeedsRepair: initiallyNeedsRepair,
          recoveryFocus: _CollectionRowContext.maybeOf(context)?.recoveryFocus,
          disclosureFocus: _CollectionRowContext.maybeOf(context)
              ?.disclosureFocus,
        ),
      ),
      CollectionEntryLayout.disclosure => _GeneratedCollectionDisclosure(
        header: generatedHeader(),
        inside: inside,
        initiallyNeedsRepair: initiallyNeedsRepair,
        body: editor.renderStandalone(context),
        scope: editor.scope,
        collectionControls: controls,
      ),
    };
    final inset = appearance?.itemPadding;
    final apart = EdgeInsets.only(
      bottom: last ? 0 : _collectionSpacing(context, appearance),
    );
    // One field is a box of its own already.
    if (editor.effectiveInline && !(appearance?.looksItems ?? false)) {
      return Padding(padding: apart, child: child);
    }
    return Padding(
      padding: apart,
      child: _collectionSurface(
        context,
        appearance,
        scope,
        owner,
        Padding(
          padding: inset != null
              ? _presentationInsets(inset)
              : editor.effectiveInline
              ? EdgeInsets.all(context.spacing.space2)
              : EdgeInsets.zero,
          child: child,
        ),
      ),
    );
  }
}

// Scalar map keys provide a readable fallback title.
extension _CollectionKeyTitle on skir.DataValue {
  String? get collectionKeyTitle {
    final caseName = enumCaseName;
    if (caseName != null) return caseName;
    final payload = authoredPayload;
    final readable = switch (payload) {
      skir.DataValue_stringValueWrapper() ||
      skir.DataValue_booleanWrapper() ||
      skir.DataValue_integerWrapper() ||
      skir.DataValue_floatWrapper() ||
      skir.DataValue_decimalWrapper() ||
      skir.DataValue_timestampWrapper() ||
      skir.DataValue_durationWrapper() => true,
      _ => false,
    };
    if (!readable) return null;
    final text = portableExpressionDisplayText(payload);
    return text.trim().isEmpty ? null : text;
  }
}

// Generated titles are literals rebuilt from the current rendered snapshot.
// Header expressions authored by a presentation keep their own scope.
skir.PresentationHeader _generatedEntryHeader(String title) =>
    skir.PresentationHeader(
      binding: null,
      title: skir.PresentationHeaderTitle.wrapText(
        skir.ExpressionNode.wrapLiteral(skir.DataValue.wrapStringValue(title)),
      ),
      description: null,
      initiallyExpanded: null,
      items: const [],
      headerPadding: null,
      contentPadding: null,
    );

Widget _headerWithCollectionOperations(
  _ScopedCollectionHeader root,
  Widget body,
  List<_SuppliedHeaderControl> parentControls, {
  required skir.PresentationHeader Function() fallbackHeader,
  required bool initiallyNeedsRepair,
  String? inside,
  FocusNode? recoveryFocus,
  FocusNode? disclosureFocus,
}) {
  final supplied = [...root.controls, ...parentControls];
  if (root.header == null) {
    return _GeneratedCollectionDisclosure(
      header: fallbackHeader(),
      inside: inside,
      initiallyNeedsRepair: initiallyNeedsRepair,
      body: body,
      scope: root.scope,
      collectionControls: supplied,
    );
  }
  return _AuthoredPresentationHeader(
    header: root.header!,
    scope: root.scope,
    body: body,
    boxed: true,
    collectionControls: supplied,
    collectionRecoveryFocusNode: recoveryFocus,
    collectionDisclosureFocusNode: disclosureFocus,
  );
}

// add uses _addSequenceItem for lists and links, or scope.addMapRow for maps.
_SuppliedHeaderControl? _collectionAdd({
  required bool allowAdd,
  required PortablePresentationScope mutationScope,
  required skir.CollectionContent? content,
  required String fallbackLabel,
  required IconData fallbackIcon,
  required void Function(BuildContext) add,
  FocusNode? focusNode,
}) {
  if (!allowAdd) return null;
  return _SuppliedHeaderControl(
    // Host default creation has no guessed authored command equivalent.
    command: null,
    build: (context) => _operationAppearance(
      content,
      mutationScope,
      (size) => Button.icon(
        size: size,
        focusNode: focusNode,
        label: _operationText(
          mutationScope,
          content?.operationTooltip ?? content?.addLabel,
          fallbackLabel,
        ),
        onPressed: mutationScope.canExecuteAction ? () => add(context) : null,
        icon: _operationGlyph(
          content?.addIcon,
          mutationScope,
          Icon(fallbackIcon),
        ),
      ),
    ),
  );
}

/// The buttons below the items that each add one in their own way.
class _CollectionAdditions extends StatelessWidget {
  const _CollectionAdditions({
    required this.additions,
    required this.scope,
    this.firstFocus,
  });

  final List<({skir.CollectionAddition says, void Function(BuildContext) add})>
  additions;
  final PortablePresentationScope scope;
  final FocusNode? firstFocus;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: context.spacing.space2,
    runSpacing: context.spacing.space2,
    children: [
      for (final (index, (:says, :add)) in additions.indexed)
        Button(
          label: _actionText(scope, says.label)!,
          tooltip: _actionText(scope, says.about),
          icon: Icones(_actionText(scope, says.icon)),
          size: ButtonSize.small,
          strength: index == 0 ? ButtonStrength.soft : ButtonStrength.plain,
          focusNode: index == 0 ? firstFocus : null,
          onPressed: scope.canExecuteAction ? () => add(context) : null,
        ),
    ],
  );
}

class _GeneratedCollectionDisclosure extends HookWidget {
  const _GeneratedCollectionDisclosure({
    required this.initiallyNeedsRepair,
    required this.header,
    required this.body,
    required this.scope,
    required this.collectionControls,
    this.inside,
  });
  final String? inside;
  final bool initiallyNeedsRepair;
  final skir.PresentationHeader header;
  final Widget body;
  final PortablePresentationScope scope;
  final List<_SuppliedHeaderControl> collectionControls;

  @override
  Widget build(BuildContext context) {
    // Capture once per keyed row instance, not once per value refresh.
    final initialExpanded = useMemoized(() => initiallyNeedsRepair);
    final generated = (header.toMutable()..initiallyExpanded = initialExpanded)
        .toFrozen();
    return _AuthoredPresentationHeader(
      header: generated,
      body: body,
      scope: scope,
      boxed: true,
      inside: inside,
      collectionControls: collectionControls,
      collectionRecoveryFocusNode: _CollectionRowContext.maybeOf(context)
          ?.recoveryFocus,
      collectionDisclosureFocusNode: _CollectionRowContext.maybeOf(context)
          ?.disclosureFocus,
    );
  }
}

extension CollectionMovement on PortablePresentationScope {
  void moveCollectionItem({
    required skir.BindingRef collection,
    required List<skir.ListItem> items,
    required skir.ItemId item,
    required int destination,
  }) {
    if (!canExecuteAction) return;
    final from = items.indexWhere((candidate) => candidate.id == item);
    if (from < 0 || destination < 0 || destination >= items.length) return;
    if (from == destination) return;
    final remaining = [...items]..removeAt(from);
    final after = destination == 0 ? null : remaining[destination - 1].id;
    moveListItem(collection, item, after);
  }
}

class CollectionSequence extends StatelessWidget {
  const CollectionSequence({
    required this.scope,
    required this.collection,
    required this.items,
    required this.allowReorder,
    required this.entryBuilder,
    required this.spacing,
    super.key,
  });

  /// What an entry keeps free below it, unless it is the last one.
  final double spacing;
  final PortablePresentationScope scope;
  final skir.BindingRef collection;
  final List<skir.ListItem> items;
  final bool allowReorder;
  final Widget Function(BuildContext, skir.ListItem, int) entryBuilder;

  // ReorderableListView promotes this stable source key to its own global
  // child key, preserving the editor through moves into its drag proxy.
  Widget _entry(int index) => KeyedSubtree(
    key: ValueKey(items[index].id.value),
    child: Builder(
      builder: (context) => entryBuilder(context, items[index], index),
    ),
  );

  void _move(BuildContext context, skir.ItemId item, int destination) {
    if (!allowReorder || !scope.canExecuteAction) return;
    _CollectionInteractionScope.invalidateAncestors(context);
    scope.moveCollectionItem(
      collection: collection,
      items: items,
      item: item,
      destination: destination,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!allowReorder) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [for (var i = 0; i < items.length; i++) _entry(i)],
      );
    }
    return ReorderableListView.builder(
      buildDefaultDragHandles: false,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: items.length,
      itemBuilder: (_, index) => _entry(index),
      proxyDecorator: (child, index, animation) => _collectionDragScopes(
        context,
        _LiftedEntry(
          lift: animation,
          below: index == items.length - 1 ? 0 : spacing,
          child: child,
        ),
      ),
      onReorderStart: (_) =>
          _CollectionInteractionScope.invalidateAncestors(context),
      onReorderItem: (from, to) => _move(context, items[from].id, to),
    );
  }

  Widget handle(
    BuildContext context,
    int index,
    PortablePresentationScope itemScope, {
    Widget? icon,
    String? label,
  }) => _AuthoredReorderHandle(
    index: index,
    label: label ?? "Reorder item ${index + 1}",
    icon: icon,
    enabled:
        allowReorder && scope.canExecuteAction && itemScope.canExecuteAction,
    canMoveEarlier: index > 0,
    canMoveLater: index + 1 < items.length,
    onMoveEarlier: () {
      if (!itemScope.canExecuteAction) return;
      _move(context, items[index].id, index - 1);
    },
    onMoveLater: () {
      if (!itemScope.canExecuteAction) return;
      _move(context, items[index].id, index + 1);
    },
  );
}

/// An entry held over the others, on a card with the same room on every side.
class _LiftedEntry extends StatelessWidget {
  const _LiftedEntry({
    required this.lift,
    required this.below,
    required this.child,
  });

  final Animation<double> lift;

  /// What [child] keeps free below it, which is not part of the card.
  final double below;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final room = context.spacing.space1;
    return MouseRegion(
      cursor: SystemMouseCursors.grabbing,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: -room,
            top: -room,
            right: -room,
            bottom: below - room,
            child: AnimatedBuilder(
              animation: lift,
              builder: (context, _) => Material(
                color: context.colors.surfaceRaised,
                borderRadius: context.shapes.mediumBorderRadius,
                shadowColor: context.colors.shadow,
                elevation: 6 * Curves.easeInOut.transform(lift.value),
              ),
            ),
          ),
          Material(type: MaterialType.transparency, child: child),
        ],
      ),
    );
  }
}

// Flutter transports themes for a drag proxy, but portable scopes are not
// themes. Forward their existing owners into the root overlay, retaining
// the original ancestor order. Popup overlays keep their normal viewport.
Widget _collectionDragScopes(BuildContext source, Widget child) {
  final wrappers = <Widget Function(Widget)>[];
  source.visitAncestorElements((element) {
    final inherited = element.widget;
    switch (inherited) {
      case _CollectionInteractionScope(:final owner):
        wrappers.add(
          (child) => _CollectionInteractionScope(owner: owner, child: child),
        );
      case _CollectionRowContext(:final binding):
        wrappers.add(
          (child) => _CollectionRowContext(binding: binding, child: child),
        );
      case PortableDiagnosticScope(:final tree, :final placement):
        wrappers.add(
          (child) => PortableDiagnosticScope(
            tree: tree,
            placement: placement,
            child: child,
          ),
        );
      case _PortableDiagnosticParent(:final id):
        wrappers.add(
          (child) => _PortableDiagnosticParent(id: id, child: child),
        );
      case PortableLocationRevealScope(:final controller, :final presentation):
        wrappers.add(
          (child) => PortableLocationRevealScope(
            controller: controller,
            presentation: presentation,
            child: child,
          ),
        );
      case _PortableHeaderTitle(:final title, :final about):
        wrappers.add(
          (child) =>
              _PortableHeaderTitle(title: title, about: about, child: child),
        );
      case BlockDepth(:final depth):
        wrappers.add((child) => BlockDepth(depth: depth, child: child));
      case _PortableControlStateScope(:final controller):
        wrappers.add(
          (child) =>
              _PortableControlStateScope(controller: controller, child: child),
        );
      case PortableControlDiagnostics(
        :final identity,
        :final invalid,
        :final onValidationChanged,
      ):
        wrappers.add(
          (child) => PortableControlDiagnostics(
            identity: identity,
            invalid: invalid,
            onValidationChanged: onValidationChanged,
            child: child,
          ),
        );
      case PresentationInteractionScope(:final value):
        wrappers.add(
          (child) => PresentationInteractionScope(value: value, child: child),
        );
      case PresentationEnvironment(:final host):
        wrappers.add(
          (child) => PresentationEnvironment(host: host, child: child),
        );
      case PortableResourcesInteractionScope(
        :final itemBuilder,
        :final layoutBuilder,
      ):
        wrappers.add(
          (child) => PortableResourcesInteractionScope(
            itemBuilder: itemBuilder,
            layoutBuilder: layoutBuilder,
            child: child,
          ),
        );
      case _CollectionMenuInvocation(:final origin, :final row, :final close):
        wrappers.add(
          (child) => _CollectionMenuInvocation(
            origin: origin,
            row: row,
            close: close,
            child: child,
          ),
        );
      default:
        break;
    }
    return true;
  });
  var proxy = child;
  for (final wrap in wrappers) {
    proxy = wrap(proxy);
  }
  return proxy;
}

// Keep the same Wrap subtree across widths to preserve both input controllers.
Widget _inlineMapPair({
  required BuildContext context,
  required Widget keyEditor,
  required Widget valueEditor,
}) {
  final gap = context.spacing.space2;
  return LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.maxWidth;
      // Reserve enough width for the value while keeping readable keys.
      const minimumKey = 120.0;
      const minimumValue = 180.0;
      const maximumKey = 220.0;
      final sideBySide = width >= minimumKey + gap + minimumValue;
      final keyWidth = sideBySide
          ? (width * 0.35).clamp(minimumKey, maximumKey)
          : width;
      final valueWidth = sideBySide ? width - keyWidth - gap : width;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          SizedBox(
            key: const ValueKey("keyEditor"),
            width: keyWidth,
            child: keyEditor,
          ),
          SizedBox(
            key: const ValueKey("valueEditor"),
            width: valueWidth,
            child: valueEditor,
          ),
        ],
      );
    },
  );
}

Widget _structuredMapBody({
  required BuildContext context,
  required Widget keyEditor,
  required Widget valueEditor,
}) => Column(
  crossAxisAlignment: CrossAxisAlignment.stretch,
  children: [
    keyEditor,
    SizedBox(height: context.spacing.space3),
    valueEditor,
  ],
);

extension _CollectionFocusCallers on PortablePresentationNodeRenderer {
  void runGeneratedRemove({
    required _CollectionRowBinding row,
    required PortablePresentationScope scope,
    required skir.EditorAction action,
  }) {
    final origin = row.focus?.captureOrigin(row.row);
    final recovery = row.focus;
    if (recovery == null) {
      unawaited(scope.executeAction(action));
      return;
    }
    unawaited(
      recovery.removeLocal(
        row: row.row,
        scope: scope,
        action: action,
        origin: origin,
      ),
    );
  }

  _SuppliedHeaderControl generatedRemove({
    required _CollectionRowBinding row,
    required PortablePresentationScope scope,
    required skir.EditorAction action,
    required skir.CollectionContent? content,
  }) => _SuppliedHeaderControl(
    command: scope.collectionRemovalCommand(action),
    build: (context) => _operationAppearance(
      content,
      scope,
      (size) => Button.icon(
        size: size,
        focusNode: row.recoveryFocus,
        color: context.colors.danger,
        hold: const ButtonHold.light("You can undo this."),
        label: _operationText(
          scope,
          content?.operationTooltip ?? content?.removeLabel,
          action is skir.EditorAction_localWrapper &&
                  action.value is skir.LocalEditorAction_removeMapRowWrapper
              ? "Remove row"
              : "Remove item",
        ),
        onPressed: scope.canExecuteAction
            ? () => runGeneratedRemove(row: row, scope: scope, action: action)
            : null,
        icon: _operationGlyph(
          content?.removeIcon,
          scope,
          const Icon(Icons.delete_outline),
        ),
      ),
    ),
  );

  Widget collectionRowWithFocus({
    required skir.ItemId id,
    required _CollectionEditorContinuation editor,
    required PortablePresentationScope scope,
    required skir.PresentationNode owner,
    required skir.PresentationHeader Function() generatedHeader,
    required bool initiallyNeedsRepair,
    required List<_SuppliedHeaderControl> controls,
    required skir.EditorAction? permittedRemove,
    required skir.CollectionAppearance? appearance,
    required skir.CollectionContent? content,
    required bool last,
    String? inside,
  }) => _MountedCollectionRow(
    key: ValueKey(id.value),
    row: id,
    builder: (context, row) => _CollectionEntry(
      editor: editor,
      controls: [
        ...controls,
        if (permittedRemove != null)
          generatedRemove(
            row: row,
            // The action targets the containing collection. Child presentation
            // bindings may shadow its binding ID, so retain the source scope
            // while applying the effective editor permissions.
            scope: scope
                .withEnabled(editor.scope.enabled)
                .withReadOnly(editor.scope.readOnly),
            action: permittedRemove,
            content: content,
          ),
      ],
      generatedHeader: generatedHeader,
      inside: inside,
      initiallyNeedsRepair: initiallyNeedsRepair,
      scope: scope,
      owner: owner,
      last: last,
      appearance: appearance,
    ),
  );

  void runCollectionAdd({
    required BuildContext context,
    required void Function(BuildContext) add,
  }) {
    _CollectionInteractionScope.invalidateAncestors(context);
    add(context);
  }

  void runCollectionClear({
    required _CollectionRowBinding row,
    required PortablePresentationScope scope,
    required skir.BindingRef reference,
    required skir.LinkOccurrence occurrence,
  }) {
    final origin = row.focus?.captureOrigin(row.row);
    final recovery = row.focus;
    if (recovery == null) {
      unawaited(
        scope.clearLinkedOccurrence(
          reference: reference,
          occurrence: occurrence,
        ),
      );
      return;
    }
    unawaited(
      recovery.clearLink(
        row: row.row,
        scope: scope,
        reference: reference,
        occurrence: occurrence,
        origin: origin,
      ),
    );
  }
}

extension _CollectionHeaderFocus on PortablePresentationNodeRenderer {
  Widget collectionWithFocus({
    required PortablePresentationScope scope,
    required skir.BindingRef reference,
    required _CollectionRemovalKind removalKind,
    required List<skir.ItemId> renderedOrder,
    required _ScopedCollectionHeader? sourceHeader,
    required skir.PresentationHeader Function() fallbackHeader,
    required WidgetBuilder buildBody,
    required bool allowAdd,
    required skir.CollectionContent? content,
    required String addLabel,
    required IconData addIcon,
    required void Function(BuildContext) add,

    /// The ways to add an item here, for the buttons its [content] asks for.
    Map<skir.AdditionWay, void Function(BuildContext)> ways = const {},
    Widget Function(_ScopedCollectionHeader, Widget)? headerBuilder,
  }) => _MountedCollectionInteraction(
    key: ValueKey(scope.authoredAliases.resolve(reference)),
    scope: scope,
    reference: reference,
    removalKind: removalKind,
    renderedOrder: renderedOrder,
    builder: (context) {
      final interaction = _CollectionInteractionScope.of(context);
      final additions = [
        if (allowAdd)
          for (final says
              in content?.additions ?? const <skir.CollectionAddition>[])
            if (ways[says.way] case final add?)
              (
                says: says,
                add: (BuildContext context) =>
                    runCollectionAdd(context: context, add: add),
              ),
      ];
      final addControl = _collectionAdd(
        allowAdd: allowAdd && additions.isEmpty,
        mutationScope: scope,
        content: content,
        fallbackLabel: addLabel,
        fallbackIcon: addIcon,
        focusNode: interaction.addFocus,
        add: (context) => runCollectionAdd(context: context, add: add),
      );
      // Own the header and Add inside the same mounted collection as its rows.
      try {
        final items = buildBody(context);
        final body = additions.isEmpty
            ? items
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  items,
                  SizedBox(height: context.spacing.space2),
                  _CollectionAdditions(
                    additions: additions,
                    scope: scope,
                    firstFocus: interaction.addFocus,
                  ),
                ],
              );
        final scopedHeader = _ScopedCollectionHeader(
          header: sourceHeader?.header,
          scope: sourceHeader?.scope ?? scope,
          controls: [
            _SuppliedHeaderControl(
              command: null,
              saysEmpty: renderedOrder.isEmpty,
              build: (context) => _ItemCount(renderedOrder.length),
            ),
            ?addControl,
          ],
        );
        if (headerBuilder != null) return headerBuilder(scopedHeader, body);
        return _AuthoredPresentationHeader(
          header: scopedHeader.header ?? fallbackHeader(),
          scope: scopedHeader.scope,
          body: body,
          collectionControls: scopedHeader.controls,
        );
      } on PresentationValueFailure catch (failure) {
        return _diagnostic(failure.message);
      } on FormatException catch (failure) {
        return _diagnostic(failure.message);
      }
    },
  );
}

/// How many items a list holds, which also tells it while it is folded.
class _ItemCount extends StatelessWidget {
  const _ItemCount(this.count);

  final int count;

  @override
  Widget build(BuildContext context) => Text(
    count == 0 ? "None yet" : "$count",
    semanticsLabel: switch (count) {
      0 => null,
      1 => "1 item",
      _ => "$count items",
    },
    style: context.theme.textTheme.labelMedium?.copyWith(
      color: Surface.secondaryForegroundOf(context),
      fontFeatures: const [FontFeature.tabularFigures()],
    ),
  );
}

// Standalone collections reveal their contents; item disclosures own their
// initial repair policy separately.
skir.PresentationHeader _generatedCollectionHeader(String title) =>
    (_generatedEntryHeader(
      title,
    ).toMutable()..initiallyExpanded = true).toFrozen();

/// The collection row already owns the surface around its effective editor.
class _CollectionInlineEditor extends InheritedWidget {
  const _CollectionInlineEditor({required super.child});

  static bool contains(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_CollectionInlineEditor>() !=
      null;

  @override
  bool updateShouldNotify(_CollectionInlineEditor oldWidget) => false;
}

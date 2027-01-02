part of "../portable_presentation_renderer.dart";

extension _PortableSelectionRendering on PortablePresentationNodeRenderer {
  Widget _renderSelection(
    skir.SelectionElement selection,
    PortablePresentationScope childScope,
  ) {
    final rules = [
      for (final rule in selection.rules) _SelectionRule.of(rule, childScope),
    ];
    if (rules.contains(null)) {
      return _diagnostic("A collection of the selection is unavailable");
    }
    return _Selection(
      rules: rules.nonNulls.toList(),
      emptyText: _actionText(childScope, selection.emptyText),
      scope: childScope,
    );
  }
}

/// What a list input and a set input say alike.
@immutable
final class _SelectionInput {
  const _SelectionInput({
    required this.control,
    required this.itemPresentation,
    required this.itemBinding,
    required this.allowAdd,
    required this.allowRemove,
    required this.appearance,
    required this.content,
  });

  static _SelectionInput? of(
    skir.PresentationElement? element,
  ) => switch (element) {
    skir.PresentationElement_listInputWrapper(:final value) => _SelectionInput(
      control: value.control,
      itemPresentation: value.itemPresentation,
      itemBinding: value.itemBinding,
      allowAdd: value.allowAdd,
      allowRemove: value.allowRemove,
      appearance: value.appearance,
      content: value.content,
    ),
    skir.PresentationElement_setInputWrapper(:final value) => _SelectionInput(
      control: value.control,
      itemPresentation: value.itemPresentation,
      itemBinding: value.itemBinding,
      allowAdd: value.allowAdd,
      allowRemove: value.allowRemove,
      appearance: value.appearance,
      content: value.content,
    ),
    _ => null,
  };

  final skir.BoundControl control;
  final skir.PresentationNode? itemPresentation;
  final skir.BindingDeclaration itemBinding;
  final bool allowAdd;
  final bool allowRemove;
  final skir.CollectionAppearance? appearance;
  final skir.CollectionContent? content;
}

/// One collection of a selection, and what its items stand for.
final class _SelectionRule {
  const _SelectionRule({
    required this.says,
    required this.owner,
    required this.scope,
    required this.input,
    required this.items,
    required this.collection,
    required this.link,
  });

  static _SelectionRule? of(
    skir.SelectionRule rule,
    PortablePresentationScope around,
  ) {
    final input = _SelectionInput.of(rule.items.element);
    if (input == null) return null;
    final owner = PortablePresentationNodeRenderer(
      node: rule.items,
      scope: around,
    );
    final scope = owner.prepareNode().scope;
    final value = scope.read(input.control.binding);
    final items =
        value?.authoredItems?.toList() ??
        (value?.authoredPayload == skir.DataValue.unfilled
            ? const <skir.ListItem>[]
            : null);
    final collection = scope.location(input.control.binding);
    final link = owner._linkInItemsOf(input.control.binding, scope);
    if (items == null || collection == null || link == null) return null;
    return _SelectionRule(
      says: rule,
      owner: owner,
      scope: scope,
      input: input,
      items: items,
      collection: collection,
      link: link,
    );
  }

  final skir.SelectionRule says;
  final PortablePresentationNodeRenderer owner;
  final PortablePresentationScope scope;
  final _SelectionInput input;
  final List<skir.ListItem> items;
  final skir.ValueLocation collection;

  /// Where each item holds its link.
  final skir.ValuePath link;

  /// Whether what it names counts, or never does.
  bool get takesIn => says.effect == skir.SelectionEffect.takesIn;
  skir.SelectionReach? get reach => says.reach;

  skir.LinkControl? get _linkControl =>
      switch (input.itemPresentation?.element) {
        skir.PresentationElement_linkInputWrapper(:final value) => value,
        _ => null,
      };

  skir.ResourceId? targetOf(skir.ListItem item) =>
      item.value.editorValueAt(link)?.authoredLink?.target.resource;

  /// The resources [item] is about, by their name. What holds the selection
  /// never selects itself.
  List<skir.ResourceId> reachedBy(skir.ListItem item) {
    final target = targetOf(item);
    if (target == null) return const [];
    final Object? host = scope.host;
    final reach = this.reach;
    if (reach == null || host is! PortableLinkHost) return [target];
    final found = scope.answer((#reached, reach, target), () {
      final found = host.whatLinksTo(
        target,
        ends: reach.ends,
        through: reach.through,
      )..remove(scope.resource);
      return found.toList()
        ..sort((left, right) => left.value.compareTo(right.value));
    });
    String nameOf(skir.ResourceId resource) =>
        scope.shownAppearanceOf(resource)?.name.toLowerCase() ?? "";
    return found.sortedBy(nameOf);
  }

  skir.EditorAction removalOf(skir.ListItem item) =>
      skir.EditorAction.wrapLocal(
        skir.LocalEditorAction.createRemoveListItem(
          target: input.control.binding,
          item: item.id,
        ),
      );

  /// The ways an item can be added that its presentation offers.
  List<({skir.CollectionAddition says, void Function(BuildContext) add})>
  get additions {
    if (!input.allowAdd) return const [];
    final ways = owner._waysToLink(
      input.control.binding,
      _linkControl,
      collection: collection,
      scope: scope,
    );
    return [
      for (final says
          in input.content?.additions ?? const <skir.CollectionAddition>[])
        if (ways[says.way] case final add?) (says: says, add: add),
    ];
  }

  /// Names [resource] in a new item, without asking which.
  Future<void> name(skir.ResourceId resource) async {
    final Object? host = scope.host;
    if (host is! PortableLinkHost) return;
    final item = skir.ItemId(value: "panel:${const Uuid().v4()}");
    final planned = host.planLink(
      skir.ValueLocation(
        resource: collection.resource,
        path: collection.path.item(item).followedBy(link),
      ),
      targets: [resource],
      context: scope.invocation,
    );
    switch (planned) {
      case PortableLinkPlanUnavailable(:final message):
        scope.reportStatus?.call(message);
      case PortableLinkPlanReady(:final plans):
        for (final plan in plans) {
          for (final target in plan.targets) {
            final way = plan.waysTo(target).firstOrNull;
            if (target.disabledReason != null || way == null) continue;
            return _connectLink(
              scope: scope,
              host: host,
              reference: input.control.binding,
              plan: plan,
              target: target,
              counterpart: way,
            );
          }
        }
    }
  }
}

/// What takes resources in and what leaves them out as one list: what counts
/// first, then what never does, and below them how to add either.
final class _Selection extends HookWidget {
  const _Selection({
    required this.rules,
    required this.emptyText,
    required this.scope,
  });

  final List<_SelectionRule> rules;
  final String? emptyText;
  final PortablePresentationScope scope;

  Iterable<_SelectionRule> get _taking => rules.where((rule) => rule.takesIn);
  Iterable<_SelectionRule> get _leaving => rules.where((rule) => !rule.takesIn);

  @override
  Widget build(BuildContext context) {
    final leave = useFocusNode();
    // What is named stays out through the rule that names it.
    final out = <skir.ResourceId, ({_SelectionRule rule, skir.ListItem by})>{
      for (final rule in _leaving.toList().reversed)
        for (final item in rule.items)
          for (final resource in rule.reachedBy(item))
            resource: (rule: rule, by: item),
    };
    final leavesOut =
        _leaving.any((rule) => rule.items.isNotEmpty) ||
        _taking.any((rule) => rule.reach != null && rule.items.isNotEmpty);
    final ordered = [..._taking, ..._leaving];

    Widget from(int index, Map<_SelectionRule, FocusNode> additions) {
      if (index == ordered.length) {
        return _SelectionAdditions(
          taking: [
            for (final rule in _taking)
              for (final addition in rule.additions)
                _SelectionAddition(rule, addition.says, addition.add),
          ],
          leaving: [
            if (leavesOut)
              for (final rule in _leaving)
                for (final addition in rule.additions)
                  _SelectionAddition(rule, addition.says, addition.add),
          ],
          focus: additions,
          leave: leave,
          scope: scope,
        );
      }
      final rule = ordered[index];
      final begins =
          !rule.takesIn &&
          rule.items.isNotEmpty &&
          ordered.take(index).every((it) => it.takesIn || it.items.isEmpty);
      return _MountedCollectionInteraction(
        key: ValueKey(
          rule.scope.authoredAliases.resolve(rule.input.control.binding),
        ),
        scope: rule.scope,
        reference: rule.input.control.binding,
        removalKind: _CollectionRemovalKind.listItem,
        renderedOrder: [for (final item in rule.items) item.id],
        builder: (context) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (begins)
              Padding(
                padding: EdgeInsets.only(
                  top: context.spacing.space2,
                  bottom: context.spacing.space2,
                ),
                child: Text(
                  "Left out",
                  style: context.theme.textTheme.labelMedium?.copyWith(
                    color: Surface.secondaryForegroundOf(context),
                  ),
                ),
              ),
            rule.owner._decorateCollection(
              rule.input.control,
              rule.scope,
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final item in rule.items)
                    _SelectionItem(
                      key: ValueKey(item.id.value),
                      rule: rule,
                      item: item,
                      out: out,
                      names: _leaving
                          .where(
                            (rule) => rule.reach == null && rule.input.allowAdd,
                          )
                          .firstOrNull,
                    ),
                ],
              ),
            ),
            from(index + 1, {
              ...additions,
              rule: _CollectionInteractionScope.of(context).addFocus,
            }),
          ],
        ),
      );
    }

    final nothing = rules.every((rule) => rule.items.isEmpty);
    final whole = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (nothing && (emptyText?.isNotEmpty ?? false))
          Padding(
            padding: EdgeInsets.only(bottom: context.spacing.space3),
            child: Text(
              emptyText!,
              style: context.theme.textTheme.bodySmall?.copyWith(
                color: Surface.secondaryForegroundOf(context),
              ),
            ),
          ),
        from(0, const {}),
      ],
    );
    // What is dropped here is taken in. Leaving out is always said.
    return _taking.fold(
      whole,
      (child, rule) => PortableResourcesInteractionScope.wrapLinkField(
        context,
        rule.scope,
        rule.collection,
        child,
      ),
    );
  }
}

/// One item of a selection on one line, which unfolds into what else it holds
/// or into the resources it stands for.
final class _SelectionItem extends StatelessWidget {
  const _SelectionItem({
    required this.rule,
    required this.item,
    required this.out,
    required this.names,
    super.key,
  });

  final _SelectionRule rule;
  final skir.ListItem item;

  /// What never counts, and what says so.
  final Map<skir.ResourceId, ({_SelectionRule rule, skir.ListItem by})> out;

  /// The rule that leaves out a resource by naming it, when there is one.
  final _SelectionRule? names;

  @override
  Widget build(BuildContext context) => _MountedCollectionRow(
    row: item.id,
    builder: (context, row) {
      final scope = rule.scope;
      final target = rule.targetOf(item);
      final appearance = target == null
          ? null
          : scope.shownAppearanceOf(target);
      final told = scope.toldOf(item.value);
      final reached = rule.reach == null ? null : rule.reachedBy(item);
      final counts = reached?.where((it) => !out.containsKey(it)).length;
      final inside = switch ((reached, counts)) {
        (null, _) =>
          rule.takesIn && out.containsKey(target) ? "Left out" : told.inside,
        (final reached?, _) when !rule.takesIn =>
          reached.isEmpty ? "Nothing" : "${reached.length}",
        (_, 0 || null) => "Brings in nothing",
        (_, final counts) => "Brings in $counts",
      };
      final body = reached != null
          ? _ReachedResources(
              reached: reached,
              out: rule.takesIn ? out : const {},
              names: rule.takesIn ? names : null,
              scope: scope,
            )
          : _itemEditor(context);
      final controls = [
        if (appearance != null)
          _SuppliedHeaderControl(
            leads: true,
            build: (context) => Padding(
              padding: EdgeInsetsDirectional.only(end: context.spacing.space2),
              child: IconTheme.merge(
                data: IconThemeData(size: 18, color: appearance.accentColor),
                child: ResourceIcon(icon: appearance.icon),
              ),
            ),
          ),
        if (target != null && scope.openResource != null)
          _SuppliedHeaderControl(
            build: (context) => Revealed.makingRoom(
              child: Button.icon(
                size: ButtonSize.small,
                label: "Go to it",
                onPressed: () => scope.openResource!(target),
                icon: const Icon(Icons.arrow_outward_rounded),
              ),
            ),
          ),
        if (rule.input.allowRemove)
          rule.owner.generatedRemove(
            row: row,
            scope: scope,
            action: rule.removalOf(item),
            content: rule.input.content,
          ),
      ];
      final title = _generatedEntryHeader(
        appearance?.name ?? told.kind ?? "Nothing chosen",
      );
      return Padding(
        padding: EdgeInsets.only(
          bottom: _collectionSpacing(context, rule.input.appearance),
        ),
        child: _collectionSurface(
          context,
          rule.input.appearance,
          scope,
          rule.owner.node,
          body == null
              ? _AuthoredPresentationHeader(
                  header:
                      (title.toMutable()
                            ..contentPadding = skir.PresentationInsets.wrapAll(
                              0,
                            ))
                          .toFrozen(),
                  body: const SizedBox.shrink(),
                  scope: scope,
                  boxed: true,
                  collectionControls: controls,
                )
              : _GeneratedCollectionDisclosure(
                  header: title,
                  inside: inside,
                  initiallyNeedsRepair: target == null,
                  body: body,
                  scope: scope,
                  collectionControls: controls,
                ),
        ),
      );
    },
  );

  /// Everything the item holds, or null when that is only its link.
  Widget? _itemEditor(BuildContext context) {
    final reference = skir.BindingRef(
      bindingId: rule.input.control.binding.bindingId,
      path: rule.input.control.binding.path.item(item.id),
    );
    final itemScope = rule.scope.withBinding(reference, rule.input.itemBinding);
    if (itemScope == null) return _diagnostic("This item is unavailable");
    final editor = rule.owner.prepareListChild(
      rule.input.itemPresentation,
      rule.input.itemBinding.id,
      itemScope,
    );
    return editor.effectiveInline && rule.targetOf(item) != null
        ? null
        : editor.renderStandalone(context);
  }
}

/// The resources one item of a selection stands for. Each can be left out on
/// its own, and is used again the same way.
final class _ReachedResources extends StatelessWidget {
  const _ReachedResources({
    required this.reached,
    required this.out,
    required this.names,
    required this.scope,
  });

  final List<skir.ResourceId> reached;
  final Map<skir.ResourceId, ({_SelectionRule rule, skir.ListItem by})> out;
  final _SelectionRule? names;
  final PortablePresentationScope scope;

  @override
  Widget build(BuildContext context) => reached.isEmpty
      ? Text(
          "Nothing has it yet. What gets it later counts from then on.",
          style: context.theme.textTheme.bodySmall?.copyWith(
            color: Surface.secondaryForegroundOf(context),
          ),
        )
      : Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final resource in reached)
              KeyedSubtree(
                key: ValueKey(resource),
                child: RevealScope(child: _row(context, resource)),
              ),
          ],
        );

  Widget _row(BuildContext context, skir.ResourceId resource) {
    final appearance = scope.shownAppearanceOf(resource);
    final name = appearance?.name ?? resource.value;
    final left = out[resource];
    final quiet = Surface.secondaryForegroundOf(context);
    final open = scope.openResource;
    // Another rule can leave it out for more than this one, so only what names
    // it alone is taken back here.
    final byName = left != null && left.rule.reach == null;
    final change = switch (left) {
      null => switch (names) {
        final names? => () => unawaited(names.name(resource)),
        null => null,
      },
      (:final rule, :final by) when byName && rule.input.allowRemove =>
        () => unawaited(rule.scope.executeAction(rule.removalOf(by))),
      _ => null,
    };
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: controlHeight),
      child: Row(
        spacing: context.spacing.space2,
        children: [
          Expanded(
            child: Pressable(
              tooltip: open == null ? null : "Go to $name",
              onPressed: open == null ? null : () => open(resource),
              child: Row(
                spacing: context.spacing.space2,
                children: [
                  if (appearance != null)
                    IconTheme.merge(
                      data: IconThemeData(
                        size: 18,
                        color: left == null ? appearance.accentColor : quiet,
                      ),
                      child: ResourceIcon(icon: appearance.icon),
                    ),
                  Flexible(
                    child: AnimatedDefaultTextStyle(
                      duration: context.motion(
                        const Duration(milliseconds: 180),
                      ),
                      style: context.theme.textTheme.bodyMedium!.copyWith(
                        color: left == null ? null : quiet,
                        decoration: left == null
                            ? TextDecoration.none
                            : TextDecoration.lineThrough,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      child: Text(name),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (left != null && !byName)
            Flexible(
              child: Text(
                "Left out by ${left.rule.scope.toldOf(left.by.value).kind}",
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.theme.textTheme.bodySmall?.copyWith(
                  color: quiet,
                ),
              ),
            ),
          if (change != null)
            Revealed(
              child: Button.icon(
                size: ButtonSize.small,
                label: left == null ? "Leave out $name" : "Use $name again",
                icon: Icon(
                  left == null ? Icons.block_rounded : Icons.undo_rounded,
                ),
                onPressed: scope.canExecuteAction ? change : null,
              ),
            ),
        ],
      ),
    );
  }
}

/// One way to add an item to a rule.
@immutable
final class _SelectionAddition {
  const _SelectionAddition(this.rule, this.says, this.add);

  final _SelectionRule rule;
  final skir.CollectionAddition says;
  final void Function(BuildContext) add;

  String get label => _actionText(rule.scope, says.label)!;
  String? get about => _actionText(rule.scope, says.about);
  Widget get icon => Icones(_actionText(rule.scope, says.icon));
  VoidCallback? onPressed(BuildContext context) =>
      rule.scope.canExecuteAction ? () => add(context) : null;
}

/// A button for everything that can be taken in, and one for all that can be
/// left out.
final class _SelectionAdditions extends StatelessWidget {
  const _SelectionAdditions({
    required this.taking,
    required this.leaving,
    required this.focus,
    required this.leave,
    required this.scope,
  });

  final List<_SelectionAddition> taking;
  final List<_SelectionAddition> leaving;

  /// Where focus goes when the last item of a rule is removed.
  final Map<_SelectionRule, FocusNode> focus;
  final FocusNode leave;
  final PortablePresentationScope scope;

  @override
  Widget build(BuildContext context) {
    final first = <_SelectionRule>{};
    final buttons = Wrap(
      spacing: context.spacing.space2,
      runSpacing: context.spacing.space2,
      children: [
        for (final addition in taking)
          Button(
            label: addition.label,
            tooltip: addition.about,
            icon: const Icon(Icons.add_rounded),
            size: ButtonSize.small,
            strength: ButtonStrength.soft,
            focusNode: first.add(addition.rule) ? focus[addition.rule] : null,
            onPressed: addition.onPressed(context),
          ),
        if (leaving.isNotEmpty)
          ContextMenuRegion(
            enableGestures: false,
            items: [
              for (final addition in leaving)
                MenuItem(
                  label: addition.label,
                  detail: addition.about,
                  icon: addition.icon,
                  onPressed: addition.onPressed(context),
                ),
            ],
            builder: (context, controller, child) => Button(
              label: "Leave out",
              icon: const Icon(Icons.block_rounded),
              size: ButtonSize.small,
              strength: ButtonStrength.plain,
              focusNode: leave,
              onPressed: scope.canExecuteAction
                  ? () => controller.isOpen
                        ? controller.close()
                        : controller.open()
                  : null,
            ),
          ),
      ],
    );
    // Everything that leaves out shares one button, or none at all.
    return focus.entries
        .where((it) => !it.key.takesIn)
        .fold(
          buttons,
          (child, it) => Focus(
            focusNode: it.value,
            skipTraversal: true,
            onFocusChange: (_) {
              if (!it.value.hasPrimaryFocus) return;
              (leave.context == null ? focus[taking.firstOrNull?.rule] : leave)
                  ?.requestFocus();
            },
            child: child,
          ),
        );
  }
}

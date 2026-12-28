import "package:typewriter_panel/typewriter_panel.dart";

/// What assistive technology reads while the first results load.
const searchLoadingSemanticLabel = "Loading results";

/// Projects the controller snapshot into an interactive, scrollable result
/// tree.
///
/// Source errors and guidance appear before grouped rows, except the notice of
/// a waiting order, which stands below them. Section expansion is
/// read from and written to [SearchController], while row rendering is
/// delegated by result type identifier through [rowRenderers]. Empty states
/// replace the scroll view only when the projected row count is zero.
///
/// With [openableSections] each top level group can be shown on its own and left
/// again. The list then returns to where it was.
///
/// Once the results take a new order the person asked for, the list follows the
/// result that had the keyboard. [onFocusLost] is called when there is none.
///
/// In the command palette the keyboard stays in the query and the result that
/// Enter opens is marked, so the list scrolls to it when the mark moves, and
/// back to the top for another query.
///
/// The controller is told which rows are on screen whenever that can have
/// changed, so a source that holds a part of its results reads on in time.
class SearchTreeResults extends HookConsumerWidget {
  const SearchTreeResults({
    required this.rowRenderers,
    required this.loading,
    this.empty,
    this.shrinkWrap = false,
    this.openableSections = false,
    this.onFocusLost,
    this.held = false,
    super.key,
  });

  /// Whether to keep the last results, since something else is about to take
  /// their place.
  final bool held;

  final Map<String, SearchResultRowBuilder> rowRenderers;
  final Widget? empty;

  /// Stands in for the results while the first ones load.
  final Widget loading;
  final bool shrinkWrap;
  final bool openableSections;
  final VoidCallback? onFocusLost;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.watch(searchProvider)!;
    final collapsedIds = controller.collapsedSectionIds.sorted();
    final collapsedKey = Object.hashAll(collapsedIds);
    final snapshot = controller.snapshot;
    final openedId = controller.openedSectionId;
    final found = useMemoized(
      () => buildSearchTreeViewModel(
        nodes: controller.shownNodes,
        isCollapsed: controller.isCollapsed,
      ),
      [controller.shownNodes, openedId, collapsedKey],
    );
    final layout = SearchResultLayout.of(context);
    final answered = useRef<String?>(null);
    if (snapshot.status != .loading) answered.value = controller.query;
    final waiting = answered.value != controller.query;
    final overdue = useOverdue(waiting: waiting, about: controller.query);
    final before = useRef(found);
    // The last results stay until every source answered the new query. Its
    // answers come one by one, so the list would empty, fill and shift with
    // every letter.
    final stale =
        layout == SearchResultLayout.palette && (held || waiting && !overdue);
    if (!stale) before.value = found;
    final viewModel = before.value;

    final visibleRows = useMemoized(SearchVisibleRows.new);
    final reporting = useRef(false);
    void reportVisibleRows() {
      if (reporting.value) return;
      reporting.value = true;
      WidgetsBinding.instance
        ..addPostFrameCallback((_) {
          reporting.value = false;
          if (!context.mounted) return;
          ref.read(searchProvider)!.showRows(visibleRows.measure());
        })
        ..ensureVisualUpdate();
    }

    reportVisibleRows();

    final scroll = useScrollController();
    final resultsNode = useFocusNode(
      debugLabel: "Search results",
      skipTraversal: true,
      canRequestFocus: false,
    );
    final keyboard = useMemoized(
      () => SearchResultFocus(
        results: resultsNode,
        scroll: scroll,
        rows: visibleRows,
      ),
      [resultsNode, scroll, visibleRows],
    );
    void afterFrame(VoidCallback effect) =>
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (context.mounted) effect();
        });

    final acceptedOrders = useRef(controller.acceptedOrders);
    if (acceptedOrders.value != controller.acceptedOrders) {
      acceptedOrders.value = controller.acceptedOrders;
      // Read now, since the row or the notice may leave in this build.
      final focused = keyboard.current;
      if (focused != null || keyboard.isOnNotice) {
        final id = focused ?? controller.currentPreview?.id;
        afterFrame(
          () => keyboard.follow(
            id,
            order: [
              for (final group in viewModel.groups) ...[
                ?group.section,
                ...group.rows,
              ],
            ],
            onLost: () => onFocusLost?.call(),
          ),
        );
      }
    }

    final marked = useRef(controller.currentPreview?.id);
    final query = useRef(controller.query);
    final requeried = query.value != controller.query;
    final markMoved = marked.value != controller.currentPreview?.id;
    query.value = controller.query;
    marked.value = controller.currentPreview?.id;
    if (layout == SearchResultLayout.palette && !resultsNode.hasFocus) {
      if (requeried) {
        afterFrame(() {
          if (scroll.hasClients) scroll.jumpTo(0);
        });
      } else if (controller.currentPreview?.id case final id? when markMoved) {
        afterFrame(
          () => keyboard.reveal(
            id,
            order: [
              for (final group in viewModel.groups) ...[
                ?group.section,
                ...group.rows,
              ],
            ],
          ),
        );
      }
    }

    final glide = _useRowGlide([
      for (final group in viewModel.groups) ...[
        ?group.section?.key,
        for (final row in group.rows) row.key,
      ],
    ], active: layout == SearchResultLayout.palette);
    final groupsStart = useMemoized(GlobalKey.new);
    final overview = useRef<_OverviewPlace?>(null);
    void openSection(BuildContext group, String id) {
      final offset = scroll.offset;
      final above =
          _scrollExtentBefore(group) -
          _scrollExtentBefore(groupsStart.currentContext!);
      overview.value = _OverviewPlace(
        query: controller.query,
        offset: offset,
        focused: keyboard.current,
      );
      controller.openSection(id);
      scroll.jumpTo(max(0, offset - above));
    }

    void closeSection() {
      final place = overview.value;
      controller.closeSection();
      if (place == null || place.query != controller.query) {
        scroll.jumpTo(0);
        return;
      }
      scroll.jumpTo(place.offset);
      final focused = place.focused;
      // The person went on to another result.
      if (focused == null || focused != controller.currentPreview?.id) return;
      afterFrame(() => keyboard.restore(focused));
    }

    // The controller also tells about the mark, the query and commands. None of
    // that changes the groups, and each row follows its own part of it.
    final groups = useMemoized(
      () => [
        for (final (index, group) in viewModel.groups.indexed)
          SearchTreeSectionSliver(
            key: ValueKey(group.section?.key ?? "root_group:$index"),
            group: group,
            rowRenderers: rowRenderers,
            visibleRows: visibleRows,
            glide: glide,
            opened: openedId != null && group.section?.id == openedId,
            onOpenChanged: !openableSections
                ? null
                : (context, section) => section.id == openedId
                      ? closeSection()
                      : openSection(context, section.id),
          ),
      ],
      [
        controller,
        viewModel,
        rowRenderers,
        visibleRows,
        glide,
        openedId,
        openableSections,
        scroll,
        keyboard,
      ],
    );

    if (viewModel.rowCount == 0) {
      return switch (snapshot.status) {
        .loading => loading,
        .idle ||
        .ready when empty != null && snapshot.errorSummaries.isEmpty => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (snapshot.guidance.isNotEmpty)
              Flexible(child: SearchResultEmptyState(snapshot: snapshot)),
            Flexible(child: empty!),
          ],
        ),
        _ => SearchResultEmptyState(snapshot: snapshot),
      };
    }

    final newOrderNotice = controller.newOrderNotice;
    final list = ClipRect(
      // The palette clips what reaches below the list by itself.
      clipper: VerticalClipper(
        below: glide != null && newOrderNotice == null ? 500 : 0,
      ),
      child: NotificationListener<Notification>(
        onNotification: (notification) {
          if (notification is ScrollUpdateNotification ||
              notification is ScrollMetricsNotification) {
            reportVisibleRows();
          }
          return false;
        },
        child: CustomScrollView(
          controller: scroll,
          shrinkWrap: shrinkWrap,
          clipBehavior: .none,
          slivers: [
            for (final error in snapshot.errorSummaries)
              SearchErrorSummarySliver(error: error),
            for (final guidance in snapshot.guidance)
              if (!guidance.offersNewOrder)
                SearchGuidanceSliver(guidance: guidance),
            SliverToBoxAdapter(key: groupsStart),
            ...groups,
          ],
        ),
      ),
    );
    final results = Focus(
      focusNode: resultsNode,
      includeSemantics: false,
      child: Column(
        mainAxisSize: shrinkWrap ? .min : .max,
        children: [
          Flexible(fit: shrinkWrap ? .loose : .tight, child: list),
          if (newOrderNotice != null)
            SearchNewOrderNotice(guidance: newOrderNotice),
        ],
      ),
    );
    return switch (layout) {
      SearchResultLayout.palette => ExcludeSemantics(
        excluding: stale,
        child: IgnorePointer(ignoring: stale, child: results),
      ),
      SearchResultLayout.inline => results.fadeInSoftly(context),
    };
  }
}

/// Moves results to their new place whenever [keys] change, or returns null
/// when it is not [active].
RowGlide? _useRowGlide(List<String> keys, {required bool active}) {
  final context = useContext();
  // Results that change behind something else are in place when it goes away.
  final still =
      MediaQuery.disableAnimationsOf(context) ||
      !TickerMode.valuesOf(context).enabled;
  final vsync = useSingleTickerProvider();
  final glide = useMemoized(() => RowGlide(vsync: SteadyTickers(vsync)));
  useEffect(() => glide.dispose, [glide]);
  final shown = Object.hashAll(keys);
  final previous = usePrevious(shown);
  useMemoized(() {
    if (previous == null || !active) return;
    glide.start(still ? Duration.zero : const Duration(milliseconds: 420));
  }, [shown]);
  return active ? glide : null;
}

/// Where a list was when one of its groups was opened as a full list.
final class _OverviewPlace {
  const _OverviewPlace({
    required this.query,
    required this.offset,
    required this.focused,
  });

  final String query;
  final double offset;

  /// The result that had the keyboard.
  final String? focused;
}

/// How much of its list scrolls by before the sliver of [context].
double _scrollExtentBefore(BuildContext context) =>
    (context.findRenderObject()! as RenderSliver)
        .constraints
        .precedingScrollExtent;

/// Names the action that puts results in their new order.
const searchNewOrderLabel = "Show new order";

/// Tells that the results have a new order and lets the person ask for it.
///
/// It stands below the list, so that no row moves when it comes or goes.
class SearchNewOrderNotice extends ConsumerWidget {
  const SearchNewOrderNotice({required this.guidance, super.key});

  final SearchGuidance guidance;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Padding(
      padding: EdgeInsets.symmetric(vertical: context.spacing.space1),
      child: Admonition.info(
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                liveRegion: true,
                child: LabeledMessage(
                  label: guidance.title,
                  message: guidance.description,
                  messageStyle: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ),
            SizedBox(width: context.spacing.space2),
            Button(
              label: searchNewOrderLabel,
              strength: ButtonStrength.plain,
              onPressed: () => ref.read(searchProvider)!.showNewOrder(),
            ),
          ],
        ),
      ),
    );
  }
}

/// Displays one source error summary above the result groups.
///
/// The resizing header keeps long messages compact until the user needs their
/// full content.
class SearchErrorSummarySliver extends StatelessWidget {
  const SearchErrorSummarySliver({required this.error, super.key});

  final SearchErrorSummary error;

  @override
  Widget build(BuildContext context) {
    Widget childBuilder() => Padding(
      padding: const EdgeInsets.symmetric(vertical: 2.0),
      child: _NoticeMessage(label: error.sourceLabel, message: error.message),
    );
    return SliverPadding(
      padding: EdgeInsets.symmetric(vertical: context.spacing.space1),
      sliver: SliverResizingHeader(
        minExtentPrototype: Admonition.danger(
          child: LabeledMessage(label: error.sourceLabel),
        ),
        maxExtentPrototype: Admonition.danger(child: childBuilder()),
        child: Admonition.danger(child: childBuilder()),
      ),
    );
  }
}

/// A labeled message in the full text color of the notice around it.
class _NoticeMessage extends StatelessWidget {
  const _NoticeMessage({required this.label, required this.message});

  final String? label;
  final String? message;

  @override
  Widget build(BuildContext context) => LabeledMessage(
    label: label,
    message: message,
    messageStyle: Theme.of(context).textTheme.bodySmall,
  );
}

/// Displays non blocking guidance supplied by a search source.
///
/// Guidance is rendered as a resizing informational sliver and does not alter
/// the controller snapshot or result tree.
class SearchGuidanceSliver extends StatelessWidget {
  const SearchGuidanceSliver({required this.guidance, super.key});

  final SearchGuidance guidance;

  @override
  Widget build(BuildContext context) {
    Widget childBuilder() =>
        _NoticeMessage(label: guidance.title, message: guidance.description);
    final Widget admition = Admonition.info(child: childBuilder());
    return SliverPadding(
      padding: EdgeInsets.symmetric(vertical: context.spacing.space1),
      sliver: SliverResizingHeader(
        minExtentPrototype: Admonition.danger(
          child: LabeledMessage(label: guidance.title),
        ),
        maxExtentPrototype: Admonition.danger(child: childBuilder()),
        child: admition,
      ),
    );
  }
}

/// Maps a projected tree row to its section header or source supplied result
/// renderer.
class SearchTreeRowWidget extends ConsumerWidget {
  const SearchTreeRowWidget({
    required this.row,
    required this.rowRenderers,
    required this.visibleRows,
    this.vsync,
    this.movedOn = false,
    super.key,
  });

  final SearchTreeRow row;
  final Map<String, SearchResultRowBuilder> rowRenderers;
  final SearchVisibleRows visibleRows;
  final TickerProvider? vsync;

  /// Whether this only fades out where a result was that has another place now.
  final bool movedOn;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return switch (row) {
      final SearchTreeSectionRow section => SearchTreeSectionHeader(
        row: section,
        onToggle: () => ref.read(searchProvider)!.toggleSection(section.id),
      ),
      final SearchTreeResultRow resultRow when movedOn => ExcludeFocus(
        child: _SearchTreeResultRow(
          row: resultRow,
          rowRenderers: rowRenderers,
          vsync: vsync,
        ),
      ),
      final SearchTreeResultRow resultRow => SearchRowSlot(
        id: resultRow.result.id,
        rows: visibleRows,
        child: _SearchTreeResultRow(
          row: resultRow,
          rowRenderers: rowRenderers,
          vsync: vsync,
        ),
      ),
      final SearchTreeGapRow gap => SearchRowSlot(
        id: gap.id,
        rows: visibleRows,
        isGap: true,
        child: _SearchTreeGapRow(row: gap, height: visibleRows.rowExtent),
      ),
    };
  }
}

/// Holds the place of a result that is not loaded. It moves only while the
/// source reads, so a failed read does not look like one that still runs.
class _SearchTreeGapRow extends ConsumerWidget {
  const _SearchTreeGapRow({required this.row, required this.height});

  final SearchTreeGapRow row;
  final double height;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loading = ref.watch(
      searchProvider.select(
        (controller) => controller!.snapshot.status == .loading,
      ),
    );
    final borderRadius = context.shapes.mediumBorderRadius;
    return Container(
      height: height,
      padding: EdgeInsets.only(
        left: context.spacing.space3 + row.depth * context.spacing.space4,
        top: context.spacing.space1,
        bottom: context.spacing.space1,
      ),
      child: loading
          ? const Shimmer(label: "results", child: _ResultSample())
          : Material(
              color: Theme.of(context).colorScheme.surfaceContainerLowest,
              borderRadius: borderRadius,
            ),
    );
  }
}

/// A made up result, for the shapes of a [Shimmer].
class _ResultSample extends StatelessWidget {
  const _ResultSample();

  @override
  Widget build(BuildContext context) => Row(
    spacing: context.spacing.space3,
    children: [
      SizedBox(width: context.spacing.space1),
      const Icones(MaterialSymbols.dns, size: 24),
      Expanded(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              "Name of a result",
              maxLines: 1,
              style: Theme.of(context).textTheme.labelLarge,
            ),
            Text(
              "What it is and where it belongs",
              maxLines: 1,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    ],
  );
}

class _SearchTreeResultRow extends HookConsumerWidget {
  const _SearchTreeResultRow({
    required this.row,
    required this.rowRenderers,
    this.vsync,
  });

  final SearchTreeResultRow row;
  final Map<String, SearchResultRowBuilder> rowRenderers;
  final TickerProvider? vsync;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final focused = useState(false);
    final result = row.result;
    final layout = SearchResultLayout.of(context);
    final standing = ref.watch(
      searchProvider.select(
        (controller) => SearchResultStanding.of(controller!, result, layout),
      ),
    );
    final controller = ref.watch(searchProvider.notifier)!;
    final activator = searchResultShortcutActivator(row.shortcutNumber);

    final commandState = standing.commandState;
    final commandsBusy = commandState is SearchCommandRunning;
    final commandResults = switch (commandState) {
      SearchCommandIdle() => null,
      SearchCommandRunning(:final resultIds) => resultIds,
      SearchCommandCompleted(:final resultIds) => resultIds,
      SearchCommandFailed(:final resultIds) => resultIds,
    };
    final commandConcernsThis = commandResults?.contains(result.id) ?? false;

    final rowContext = SearchResultRowContext(
      result: result,
      selected: standing.selected,
      focused: focused.value || standing.marked,
      loading: commandsBusy && commandConcernsThis,
      onTap: () {
        if (controller.selectionMode == .single) {
          controller.activate(result);
          return;
        }
        controller.toggleSelected(result.id);
      },
      shortcutActivator: activator,
    );

    final child =
        rowRenderers[result.type.rowRendererId]?.call(rowContext) ??
        MissingSearchResultRendererRow(result: result);

    void execute(SearchCommandId commandId) {
      controller.executeCommand(commandId, resultId: result.id);
    }

    final inPalette = layout == SearchResultLayout.palette;
    final SearchResultStanding(:verb, :commands, :secondary, :busy) = standing;
    final showActions = SearchActionsScope.maybeOf(context);

    Widget? commandIcon(SearchCommand command) {
      if (commandConcernsThis &&
          commandsBusy &&
          commandState.command == command.id) {
        return Builder(
          builder: (context) {
            final iconTheme = IconTheme.of(context);
            final iconSize = iconTheme.size ?? 24.0;
            final color = iconTheme.color;
            return SizedBox(
              width: iconSize,
              height: iconSize,
              child: CircularProgressIndicator(
                color: color,
                strokeWidth: 2,
                padding: const EdgeInsets.all(2),
              ),
            );
          },
        );
      }
      if (command.presentation.icon != null) {
        return Icones(command.presentation.icon);
      }
      return null;
    }

    final resultCommandIndex =
        commandResults?.indexed
            .firstWhereOrNull((element) => element.$2 == result.id)
            ?.$1 ??
        -1;

    final delay = resultCommandIndex < 0
        ? 0.ms
        : 50.ms * (resultCommandIndex + 1);

    final errorAnimation = useForwardAnimation(
      play: commandConcernsThis && commandState is SearchCommandFailed,
      delay: delay,
      vsync: vsync,
    );

    final runningAnimation = useForwardAnimation(
      play: commandConcernsThis && commandsBusy,
      delay: delay,
      vsync: vsync,
    );

    final scale = TweenSequence([
      TweenSequenceItem(
        tween: Tween(begin: 1.0, end: 0.95).curved(Curves.ease),
        weight: 1.0,
      ),
      TweenSequenceItem(
        tween: Tween(begin: 0.95, end: 1.02).curved(Curves.ease),
        weight: 2.0,
      ),
      TweenSequenceItem(
        tween: Tween(begin: 1.02, end: 1.0).curved(Curves.ease),
        weight: 1.0,
      ),
    ]).animate(runningAnimation);

    return Padding(
      padding: inPalette
          ? EdgeInsets.fromLTRB(
              2 + max(0, row.depth - 1) * context.spacing.space4,
              0,
              2,
              4,
            )
          : EdgeInsets.only(left: row.depth * context.spacing.space4),
      child: ScaleTransition(
        scale: scale,
        child: ContextMenuRegion(
          items: [
            for (final resolved in commands)
              MenuItem(
                label: resolved.command.presentation.label,
                icon: ElasticSwitcher(child: commandIcon(resolved.command)),
                onPressed:
                    commandsBusy || resolved.state is! SearchCommandEnabled
                    ? null
                    : () => execute(resolved.command.id),
              ),
          ],
          child: ManagedActionSet(
            shortcuts: [
              ActionShortcut(
                command: SearchCommands.useResult,
                label: verb,
                priority: 0,
                show: inPalette && verb != null,
                onInvoke: busy || verb == null
                    ? null
                    : (_) => controller.activate(result),
              ),
            ],
            child: Focus(
              skipTraversal: true,
              descendantsAreTraversable: true,
              onFocusChange: (hasFocus) {
                focused.value = hasFocus;
                if (!hasFocus) return;
                Scrollable.ensureVisible(
                  context,
                  alignment: 0.5,
                  alignmentPolicy: .explicit,
                  duration: 300.ms,
                  curve: Curves.easeOutCubic,
                );
                controller.preview(result);
              },
              child: !inPalette
                  ? child
                  : SearchResultControls(
                      verb: verb,
                      actions: [
                        for (final resolved in secondary)
                          SearchResultControl(
                            label: resolved.command.presentation.label,
                            icon: resolved.command.presentation.icon,
                            onPressed:
                                busy || resolved.state is! SearchCommandEnabled
                                ? null
                                : () => execute(resolved.command.id),
                          ),
                      ],
                      onMore: secondary.isEmpty || showActions == null
                          ? null
                          : () => showActions(result),
                      child: child,
                    ),
            ),
          ),
        ),
      ),
    ).animate(controller: errorAnimation, autoPlay: false).shakeX();
  }
}

/// Renders one top level tree group as a sliver group.
///
/// Top level section headers are pinned so the section remains identifiable
/// while its animated rows scroll. Loose result rows have no header.
class SearchTreeSectionSliver extends ConsumerWidget {
  const SearchTreeSectionSliver({
    required this.group,
    required this.rowRenderers,
    required this.visibleRows,
    this.glide,
    this.opened = false,
    this.onOpenChanged,
    super.key,
  });

  /// Moves the rows of all groups as one.
  final RowGlide? glide;

  final SearchTreeTopLevelGroup group;
  final Map<String, SearchResultRowBuilder> rowRenderers;
  final SearchVisibleRows visibleRows;

  /// Whether the group is shown on its own.
  final bool opened;

  /// Shows the group on its own or brings the others back, given the context of
  /// this sliver; null when groups cannot be opened.
  final void Function(BuildContext group, SearchTreeSectionRow section)?
  onOpenChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final section = group.section;
    final onOpenChanged = this.onOpenChanged;
    return SliverMainAxisGroup(
      slivers: [
        if (section != null)
          PinnedHeaderSliver(
            child: _gliding(
              SearchTreeSectionHeader(
                row: section,
                onToggle: () =>
                    ref.read(searchProvider)!.toggleSection(section.id),
                opened: opened,
                onOpenChanged: onOpenChanged == null
                    ? null
                    : () => onOpenChanged(context, section),
              ),
            ),
          ),
        SearchTreeAnimatedBody(
          rows: group.rows,
          rowRenderers: rowRenderers,
          visibleRows: visibleRows,
          glide: glide,
        ),
      ],
    );
  }

  Widget _gliding(Widget header) => switch (glide) {
    final glide? => Gliding(glide: glide, child: header),
    null => header,
  };
}

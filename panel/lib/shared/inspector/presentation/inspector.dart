import "package:typewriter_panel/typewriter_panel.dart";

part "inspector.g.dart";

/// Minimum desktop width and the lower bound used by keyboard resizing.
const double kInspectorMinSize = 200;
const double kInspectorDefaultSize = 400;
const double kInspectorMaxFactor = 3 / 8;

/// Coming in settles softly, and going away is out of the way sooner.
const _arrives = Duration(milliseconds: 280);
const _leaves = Duration(milliseconds: 200);

Duration _paneMotion(BuildContext context, {required bool shown}) =>
    context.motion(shown ? _arrives : _leaves);

const double kInspectorResizeSmallStep = 10;
const double kInspectorResizeLargeStep = 50;

/// Owns the inspector width used by desktop layout and keyboard resizing.
///
/// The provider clamps requested sizes to [kInspectorMinSize]. It does not own
/// inspector visibility, selection, or the resize gesture itself.
@riverpod
class InspectorSize extends _$InspectorSize {
  @override
  double build() {
    return kInspectorDefaultSize;
  }

  void size(double size) {
    state = max(size, kInspectorMinSize);
  }
}

/// Places the inspector beside or below [child] according to available width.
///
/// The scaffold does not own selection or focus.
class InspectorScaffold extends HookConsumerWidget {
  const InspectorScaffold({
    required this.child,
    this.margin = const EdgeInsets.only(top: 8, bottom: 8, right: 8),
    this.showInspector = true,
    super.key,
  });

  /// The label assistive technology reads for the inspector pane.
  static const semanticsLabel = "Inspector";

  final EdgeInsets margin;

  final Widget child;

  /// Whether the inspector appears beside [child]. A surface that already
  /// shows its inspector in the main area hides this one.
  final bool showInspector;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The page keeps its state, and goes on with what it does, wherever it
    // stands below. Without the key it would start over each time.
    final page = useMemoized(GlobalKey.new);
    final child = KeyedSubtree(key: page, child: this.child);
    if (!showInspector) return child;
    return LayoutBuilder(
      builder: (context, constraints) =>
          constraints.maxWidth < 3 * kInspectorMinSize
          ? MobileInspector(child: child)
          : DesktopInspector(margin: margin, child: child),
    );
  }
}

/// Renders the inspector as a draggable bottom sheet on narrow layouts.
///
/// Closing the sheet clears selection. Resizing or opening the sheet never
/// changes focus on the underlying selectable surface.
class MobileInspector extends HookConsumerWidget {
  const MobileInspector({required this.child, super.key});
  final Widget child;

  /// The height of the handle to pull the sheet up with.
  static const _handle = 24.0;

  /// What stays free around the card in the sheet.
  static EdgeInsets _marginOf(BuildContext context) =>
      EdgeInsets.all(context.spacing.space2);

  /// What the sheet shows before it is known how tall what is selected is.
  static const _least = 84.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Before it is pulled up, the sheet shows its handle and all of what is
    // selected and can be done with it.
    final header = useState(0.0);
    final peek =
        _marginOf(context).vertical + _handle + max(_least, header.value);
    return LayoutBuilder(
      builder: (context, constraints) => _InspectorSheet(
        peek: (peek / max(1, constraints.maxHeight)).clamp(0.1, 0.5),
        onHeaderHeight: (height) => header.value = height,
        child: child,
      ),
    );
  }
}

class _InspectorSheet extends HookConsumerWidget {
  const _InspectorSheet({
    required this.peek,
    required this.onHeaderHeight,
    required this.child,
  });

  /// The part of the height the sheet takes before it is pulled up.
  final double peek;
  final ValueChanged<double> onHeaderHeight;
  final Widget child;

  /// The part of the height it takes at most.
  static const _highest = 0.9;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasSelection = ref.watch(hasInspectableSelectionProvider);
    final controller = useDraggableScrollableController();
    final latest = useRef((peek: peek, hasSelection: hasSelection))
      ..value = (peek: peek, hasSelection: hasSelection);

    // Only this moves the sheet by itself. Flutter keeps a move of its own going
    // when the sheet is built again and another one starts, and then the one
    // that ends last decides whether the sheet is there.
    final motion = useAnimationController();
    final way = useRef((from: 0.0, to: 0.0));
    final byItself = useRef(false);
    void put(double size) {
      byItself.value = true;
      controller.jumpTo(size);
      byItself.value = false;
    }

    useEffect(() {
      void follow() {
        if (!controller.isAttached) return;
        final (:from, :to) = way.value;
        put(lerpDouble(from, to, Curves.easeOutCubic.transform(motion.value))!);
      }

      motion.addListener(follow);
      return () => motion.removeListener(follow);
    }, [motion, controller]);

    // The sheet is there for as long as something is selected. Flutter lets it
    // go to the stop that is nearest after a frame in which its stops changed,
    // which may be the wrong one. So each move comes right after that, and goes
    // by what is selected then.
    void settle() => WidgetsBinding.instance.addPostFrameCallback(
      (_) => scheduleMicrotask(() {
        if (!context.mounted || !controller.isAttached) return;
        final (:peek, :hasSelection) = latest.value;
        motion.stop();
        final to = hasSelection ? peek : 0.0;
        final takes = _paneMotion(context, shown: hasSelection);
        if (takes == Duration.zero) return put(to);
        way.value = (from: controller.size, to: to);
        motion.duration = takes;
        unawaited(motion.forward(from: 0));
      }),
    );

    useEffect(() {
      settle();
      return null;
    }, [controller, hasSelection, MediaQuery.widthOf(context)]);

    // One that a person pulled up stays there when what it shows gets taller or
    // lower. One that is still on its way goes to its new place.
    final before = usePrevious(peek);
    useEffect(() {
      final pulledUp =
          hasSelection &&
          before != null &&
          !motion.isAnimating &&
          controller.isAttached &&
          controller.size > before + 0.01;
      if (!pulledUp) settle();
      return null;
    }, [peek]);

    final stops = useMemoized(() => [peek, _highest], [peek]);

    return Stack(
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            return AnimatedPadding(
              duration: _paneMotion(context, shown: hasSelection),
              curve: Curves.easeOutCubic,
              padding: EdgeInsets.only(
                bottom: hasSelection ? constraints.maxHeight * peek : 0,
              ),
              child: child,
            );
          },
        ),
        NotificationListener<DraggableScrollableNotification>(
          onNotification: (notification) {
            if (byItself.value) return false;
            final down = notification.extent <= notification.minExtent;
            if (latest.value.hasSelection) {
              // A person pulled it all the way down.
              if (down) ref.read(selectionProvider.notifier).clear();
            } else if (!down && !motion.isAnimating) {
              // A hand that was still on it cannot hold it open.
              settle();
            }
            return false;
          },
          child: NotificationListener<ScrollStartNotification>(
            onNotification: (start) {
              // From here on the sheet goes where the hand goes, unless there
              // is nothing left to show.
              if (start.depth == 0 &&
                  start.dragDetails != null &&
                  latest.value.hasSelection) {
                motion.stop();
              }
              return false;
            },
            child: DraggableScrollableSheet(
              initialChildSize: 0.0,
              minChildSize: 0.0,
              maxChildSize: _highest,
              shouldCloseOnMinExtent: true,
              snapSizes: stops,
              snap: true,
              controller: controller,
              snapAnimationDuration: 200.ms,
              builder: (context, scrollController) {
                final surfaceColor = Theme.of(context).colorScheme.surface;

                return Semantics(
                  label: InspectorScaffold.semanticsLabel,
                  container: true,
                  explicitChildNodes: true,
                  child: Surface(
                    color: surfaceColor,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: surfaceColor,
                        borderRadius: context.shapes.mediumBorderRadius,
                      ),
                      child: Section(
                        margin: MobileInspector._marginOf(context),
                        child: CustomScrollView(
                          controller: scrollController,
                          slivers: [
                            const SliverPersistentHeader(
                              pinned: true,
                              delegate: DraggableSheetHandleDelegate(
                                extent: MobileInspector._handle,
                              ),
                            ),
                            PinnedHeaderSliver(
                              child: Builder(
                                builder: (context) => ColoredBox(
                                  color: Surface.colorOf(context),
                                  child: _HeightTold(
                                    onHeight: onHeaderHeight,
                                    child: const _InspectorHeader(topRoom: 0),
                                  ),
                                ),
                              ),
                            ),
                            SliverToBoxAdapter(
                              child: Padding(
                                padding: EdgeInsets.fromLTRB(
                                  context.spacing.space4,
                                  context.spacing.space2,
                                  context.spacing.space4,
                                  context.spacing.space4,
                                ),
                                child: const _InspectorContent(),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

/// Tells how tall its child is, once that is known and each time it changes.
class _HeightTold extends SingleChildRenderObjectWidget {
  const _HeightTold({required this.onHeight, required super.child});

  final ValueChanged<double> onHeight;

  @override
  _RenderHeightTold createRenderObject(BuildContext context) =>
      _RenderHeightTold(onHeight);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderHeightTold renderObject,
  ) => renderObject.onHeight = onHeight;
}

class _RenderHeightTold extends RenderProxyBox {
  _RenderHeightTold(this.onHeight);

  ValueChanged<double> onHeight;
  double? _told;

  @override
  void performLayout() {
    super.performLayout();
    final height = size.height;
    if (height == _told) return;
    _told = height;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (attached && _told == height) onHeight(height);
    });
  }
}

/// As much as a page keeps free beside the inspector.
const _handleThickness = 8.0;

/// Renders the inspector as a resizable pane on wide layouts.
///
/// The pane is visible only when the inspector has a selection. Its size is
/// retained in [InspectorSize] and clamped to the current layout constraints.
class DesktopInspector extends HookConsumerWidget {
  const DesktopInspector({
    required this.child,
    this.margin = const EdgeInsets.only(top: 8, right: 8, bottom: 8),
    super.key,
  });

  final EdgeInsets margin;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasSelection = ref.watch(hasInspectableSelectionProvider);
    final size = ref.watch(inspectorSizeProvider);
    final isDragging = useState(false);

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxSize = max<double>(
          0,
          (constraints.maxWidth * kInspectorMaxFactor).floorToDouble() - 1,
        );
        final minSize = min(kInspectorMinSize, maxSize);
        final effectiveSize = size.clamp(minSize, maxSize);
        // The edge is on the left of the inspector, so moving it left widens it.
        void moveEdge(int direction) {
          final step = HeldCommands.biggerSteps.isHeld
              ? kInspectorResizeLargeStep
              : kInspectorResizeSmallStep;
          ref
              .read(inspectorSizeProvider.notifier)
              .size((effectiveSize - direction * step).clamp(minSize, maxSize));
        }

        return Row(
          children: [
            Expanded(
              child: Stack(
                children: [
                  Positioned.fill(child: child),
                  if (hasSelection)
                    // It lies in the margin of the page, so the page keeps its
                    // place when the handle comes.
                    Positioned(
                      top: 0,
                      right: 0,
                      bottom: 0,
                      child: DragHandle(
                        semanticLabel: "Inspector width",
                        axis: Axis.horizontal,
                        minSize: minSize,
                        maxSize: maxSize,
                        normalSize: kInspectorDefaultSize,
                        getSize: () => effectiveSize,
                        onSizeChange: (v) {
                          ref
                              .read(inspectorSizeProvider.notifier)
                              .size(v.clamp(minSize, maxSize));
                        },
                        sizeResolver: (s, d) => s - d,
                        onDragStart: () => isDragging.value = true,
                        onDragEnd: () => isDragging.value = false,
                        hitThickness: _handleThickness,
                      ),
                    ),
                ],
              ),
            ),
            ManagedActionSet(
              shortcuts: [
                ActionShortcut(
                  command: SidePanelCommands.moveEdgeLeft,
                  priority: -1,
                  onInvoke: (_) => moveEdge(-1),
                ),
                ActionShortcut(
                  command: SidePanelCommands.moveEdgeRight,
                  priority: -1,
                  onInvoke: (_) => moveEdge(1),
                ),
                ActionShortcut(
                  command: SidePanelCommands.normalSize,
                  priority: -1,
                  show: effectiveSize != kInspectorDefaultSize,
                  onInvoke: (_) => ref
                      .read(inspectorSizeProvider.notifier)
                      .size(kInspectorDefaultSize.clamp(minSize, maxSize)),
                ),
              ],
              child: Padding(
                padding: EdgeInsets.only(
                  top: margin.top,
                  bottom: margin.bottom,
                ),
                child: AnimatedPadding(
                  duration: _paneMotion(context, shown: hasSelection),
                  curve: Curves.easeOutCubic,
                  padding: hasSelection
                      ? EdgeInsets.only(left: margin.left, right: margin.right)
                      : EdgeInsets.zero,
                  child: Semantics(
                    label: InspectorScaffold.semanticsLabel,
                    container: true,
                    explicitChildNodes: true,
                    child: Pane(
                      id: "inspector",
                      borderRadius: context.shapes.largeBorderRadius,
                      enabled: hasSelection,
                      margin: null,
                      child: Section(
                        margin: EdgeInsets.zero,
                        child: AnimatedContainer(
                          duration: isDragging.value
                              ? Duration.zero
                              : _paneMotion(context, shown: hasSelection),
                          curve: Curves.easeOutCubic,
                          width: hasSelection ? effectiveSize : 0,
                          height: double.infinity,
                          child: ClipRect(
                            child: OverflowBox(
                              alignment: Alignment.centerLeft,
                              minWidth: effectiveSize,
                              maxWidth: effectiveSize,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  const _InspectorHeader(),
                                  Expanded(
                                    child: SingleChildScrollView(
                                      child: Padding(
                                        padding: EdgeInsets.fromLTRB(
                                          context.spacing.space4,
                                          context.spacing.space2,
                                          context.spacing.space4,
                                          context.spacing.space4,
                                        ),
                                        child: const _InspectorContent(),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// What the inspection is about and what can be done with it. It stays in
/// place while the rest scrolls below it.
class _InspectorHeader extends ConsumerWidget {
  const _InspectorHeader({this.topRoom});

  final double? topRoom;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(inspectionSessionProvider);
    return ListenableBuilder(
      listenable: session,
      builder: (context, _) {
        final header = session.header;
        if (header == null) return const SizedBox.shrink();
        final room = context.spacing.space4;
        return Padding(
          padding: EdgeInsets.fromLTRB(
            room,
            topRoom ?? room,
            room,
            context.spacing.space2,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            spacing: context.spacing.space2,
            children: [
              ChosenArrival(
                chosen: ref.watch(selectionProvider),
                child: header,
              ),
              const InspectorOperations(),
            ],
          ),
        );
      },
    );
  }
}

/// The shape of an inspector while what is selected is on its way.
class _InspectorComing extends StatelessWidget {
  const _InspectorComing();

  @override
  Widget build(BuildContext context) => Shimmer(
    label: "Loading what you selected",
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: context.spacing.space4,
      children: [
        InspectionTitle(
          picture: const Bone(
            radius: 12,
            child: SizedBox.square(dimension: 40),
          ),
          title: "Name of the element",
          below: const Text("Kind of element"),
        ),
        for (final label in const ["Message", "Triggers", "Condition"])
          LabelledPart(
            label: label,
            child: Bone(
              radius: 8,
              child: SizedBox(
                height: context.spacing.space10,
                width: double.infinity,
              ),
            ),
          ),
      ],
    ),
  );
}

class _InspectorContent extends HookConsumerWidget {
  const _InspectorContent();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(inspectionSessionProvider);
    final keyboard = useFocusNode(
      debugLabel: "Inspector content",
      canRequestFocus: false,
      skipTraversal: true,
    );
    useKeyboardAfterLoss(ref, keyboard);
    // What a person folded stays folded when they come back to it.
    final folds = useMemoized(PageStorageBucket.new);

    final selection = ref.watch(selectionProvider);
    final content = ChosenArrival(
      chosen: selection,
      child: PresentationEnvironment(
        host: HostContext(selectionCount: selection.length)
            .within(PresentationEnvironment.hostOf(context)),
        child: ListenableBuilder(
          listenable: session,
          builder: (context, _) {
            final hosts = session.hosts;
            final body = session.body;

            if (hosts.isEmpty &&
                body == null &&
                ref.watch(inspectedSelectionProvider).isLoading) {
              return const _InspectorComing();
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: context.spacing.space4,
              children: [
                ?body,
                for (var index = 0; index < hosts.length; index++)
                  PortablePresentationRenderer(
                    key: ValueKey((selection, index)),
                    host: hosts[index],
                  ),
                if (session.header == null)
                  const InspectorOperations.atTheEnd(),
                SizedBox(height: context.spacing.space6),
              ],
            );
          },
        ),
      ),
    );
    return PageStorage(
      bucket: folds,
      child: Focus(
        focusNode: keyboard,
        includeSemantics: false,
        child: SteadyPlace(subject: selection, child: content),
      ),
    );
  }
}

/// What can be done with everything that is selected.
///
/// It goes by the selection, not by what has the focus, and leaves out what
/// does not work for all of it. The first few stand as buttons, and the rest is
/// one press further, so that what is edited starts high.
///
/// Above what is edited it takes one line at every width, and has it before it is
/// known what can be done, so nothing below ever moves.
class InspectorOperations extends HookConsumerWidget {
  const InspectorOperations({super.key}) : _staysOneLine = true;

  /// For below all that is read, where more lines push nothing away, so they
  /// can all stand there.
  const InspectorOperations.atTheEnd({super.key}) : _staysOneLine = false;

  final bool _staysOneLine;

  /// What assistive technology calls the buttons together.
  static const semanticsLabel = "Actions";

  /// What opens the menu with the rest.
  static const moreLabel = "More actions";

  /// How many stand as buttons at most.
  static const _shown = 3;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(inspectedSelectionProvider).value ?? [];
    final offered = selected.isEmpty
        ? const <SelectionOperation>[]
        : SelectionOperationsRoot.of(context)
              .operationsFor(ref, selected)
              .where((operation) => operation.showInInspector)
              .toList();
    final pending = offered.any((operation) => operation.isPending);
    final ready = offered.whereNot((operation) => operation.isPending).toList();

    // Until it is known what can be done with this, what could be done with the
    // one before stands there, as most of it is the same. It cannot be used.
    final settled = useRef(const <SelectionOperation>[]);
    if (!pending) settled.value = ready;
    final before = pending ? settled.value : const <SelectionOperation>[];
    final operations = before.isEmpty
        ? ready
        : [
            for (final one in before)
              ready.firstWhereOrNull((it) => it.name == one.name) ?? one,
          ];

    if (operations.isEmpty) {
      return Visibility.maintain(
        visible: false,
        child: pending
            ? const Button.icon(
                label: moreLabel,
                icon: Icon(Icons.more_horiz_rounded),
                size: ButtonSize.small,
                onPressed: null,
              )
            : const SizedBox.shrink(),
      );
    }
    // What has a key of its own is what people do all day.
    final byUse = [
      ...operations.whereType<ShortcutableOperation>(),
      ...operations.whereNot((it) => it is ShortcutableOperation),
    ];
    final first = byUse.take(_shown);
    final buttons = [
      ...first.whereNot((operation) => operation.destroys),
      ...first.where((operation) => operation.destroys),
    ];
    bool waits(SelectionOperation operation) =>
        pending && !ready.contains(operation);
    Widget control(SelectionOperation operation) => _Waits(
      waits: waits(operation),
      child: operation.inspectorButton(selected),
    );

    Widget more(int count) {
      final stands = buttons.take(buttons.length - count);
      final folded = operations.whereNot(stands.contains);
      return _Waits(
        waits: folded.any(waits),
        child: ContextMenuRegion(
          enableGestures: false,
          items: selectionOperationMenuItems(folded, ref),
          builder: (context, controller, _) => Button.icon(
            label: moreLabel,
            icon: const Icon(Icons.more_horiz_rounded),
            size: ButtonSize.small,
            onPressed: () =>
                controller.isOpen ? controller.close() : controller.open(),
          ),
        ),
      );
    }

    final hasMore = operations.length > buttons.length;
    final space = context.spacing.space1;
    return Semantics(
      label: semanticsLabel,
      container: true,
      explicitChildNodes: true,
      child: _staysOneLine
          ? FoldActions(
              spacing: space,
              alwaysMore: hasMore,
              more: more,
              children: buttons.map(control).toList(),
            )
          : Wrap(
              spacing: space,
              runSpacing: space,
              children: [...buttons.map(control), if (hasMore) more(0)],
            ),
    );
  }
}

/// An action that cannot be used until it is known whether it is there. Only
/// when that takes long does it look like it.
class _Waits extends StatelessWidget {
  const _Waits({required this.waits, required this.child});

  final bool waits;
  final Widget child;

  @override
  Widget build(BuildContext context) => ExcludeInteraction(
    excluding: waits,
    child: AnimatedOpacity(
      opacity: waits ? 0.45 : 1,
      duration: Duration(milliseconds: waits ? 700 : 140),
      curve: waits ? const Interval(0.6, 1) : Curves.easeOut,
      child: child,
    ),
  );
}

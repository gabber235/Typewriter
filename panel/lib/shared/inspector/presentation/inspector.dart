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

  void _move(
    BuildContext context,
    DraggableScrollableController controller,
    double size,
  ) {
    final shown = size > 0;
    final motion = _paneMotion(context, shown: shown);
    if (motion == Duration.zero) return controller.jumpTo(size);
    unawaited(
      controller.animateTo(size, duration: motion, curve: Curves.easeOutCubic),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasSelection = ref.watch(hasInspectableSelectionProvider);
    final controller = useDraggableScrollableController();
    // What a move that starts later goes to, as the height may change until then.
    final low = useRef(peek)..value = peek;

    // Ensure that after a resize the modal will show up. Reads the selection
    // when it fires: one captured at mount would close a sheet the user
    // opened in the meantime, and closing clears the selection.
    useTimer(
      200.ms,
      (timer) => _move(
        context,
        controller,
        ref.read(hasInspectableSelectionProvider) ? low.value : 0,
      ),
      repeat: false,
    );

    useEffect(
      () {
        if (controller.isAttached) {
          _move(context, controller, hasSelection ? peek : 0);
        }
        return null;
      },
      [
        controller,
        controller.isAttached,
        hasSelection,
        MediaQuery.of(context).size.width,
      ],
    );

    // Only a sheet that was open can be closed by pulling it down.
    final opened = useRef(false);

    // A sheet that is down goes along when what it shows gets taller or lower.
    final before = usePrevious(peek);
    useEffect(() {
      if (before != null &&
          hasSelection &&
          controller.isAttached &&
          controller.size <= before + 0.01) {
        // After this frame the sheet goes to the stop that is nearest, which is
        // closed while it still opens, so this comes right after that.
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => scheduleMicrotask(() {
            if (context.mounted && controller.isAttached) {
              _move(context, controller, low.value);
            }
          }),
        );
      }
      return null;
    }, [peek]);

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
            if (notification.extent >= peek * 0.9) opened.value = true;
            if (opened.value &&
                notification.extent <= notification.minExtent &&
                notification.shouldCloseOnMinExtent) {
              opened.value = false;
              ref.read(selectionProvider.notifier).clear();
            }
            return false;
          },
          child: DraggableScrollableSheet(
            initialChildSize: 0.0,
            minChildSize: 0.0,
            maxChildSize: 0.9,
            shouldCloseOnMinExtent: true,
            snapSizes: [peek, 0.9],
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
                if (session.header == null) const InspectorOperations(),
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
class InspectorOperations extends HookConsumerWidget {
  const InspectorOperations({super.key});

  /// What assistive technology calls the buttons together.
  static const semanticsLabel = "Actions";

  /// What opens the menu with the rest.
  static const moreLabel = "More actions";

  /// How many buttons fit on one line of a narrow inspector.
  static const _shown = 3;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(inspectedSelectionProvider).value ?? [];
    final operations = selected.isEmpty
        ? const <SelectionOperation>[]
        : SelectionOperationsRoot.of(context)
              .operationsFor(ref, selected)
              .where((operation) => operation.showInInspector)
              .toList();

    if (operations.isEmpty) return const SizedBox.shrink();
    // What has a key of its own is what people do all day.
    final shown = [
      ...operations.whereType<ShortcutableOperation>(),
      ...operations.whereNot((it) => it is ShortcutableOperation),
    ].take(_shown).toList();
    final rest = operations.whereNot(shown.contains);

    return Semantics(
      label: semanticsLabel,
      container: true,
      explicitChildNodes: true,
      child: Wrap(
        spacing: context.spacing.space1,
        runSpacing: context.spacing.space1,
        children: [
          for (final operation in [
            ...shown.where((operation) => !operation.destroys),
            ...shown.where((operation) => operation.destroys),
          ])
            operation.inspectorButton(selected),
          if (rest.isNotEmpty)
            ContextMenuRegion(
              enableGestures: false,
              items: selectionOperationMenuItems(rest, ref),
              builder: (context, controller, _) => Button.icon(
                label: moreLabel,
                icon: const Icon(Icons.more_horiz_rounded),
                size: ButtonSize.small,
                onPressed: () =>
                    controller.isOpen ? controller.close() : controller.open(),
              ),
            ),
        ],
      ),
    );
  }
}

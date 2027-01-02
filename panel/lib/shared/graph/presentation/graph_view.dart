part of "graph.dart";

/// How many elements with a sketch are built in one frame. The sketch stands
/// for the others until they are, so a large graph opens and moves at once.
const _builtAtOnce = 24;

/// So near to the edge a held element moves the view.
const _edge = 48.0;

/// So long it stays there first, in seconds. The way out of the graph runs over
/// its edge.
const _edgeStay = 0.35;

class _GraphView extends HookConsumerWidget {
  const _GraphView({required this.graph, required this.size});

  final Graph graph;
  final Size size;

  GraphData get data => graph.data;

  static (int, int) _delta(TraversalDirection direction) => switch (direction) {
    TraversalDirection.left => (-1, 0),
    TraversalDirection.right => (1, 0),
    TraversalDirection.up => (0, -1),
    TraversalDirection.down => (0, 1),
  };

  /// What the keyboard works on: the selection, or the one element with the
  /// keyboard when it is not part of it.
  Set<GraphIdentifier> _selectedIds(WidgetRef ref) {
    final primary = SelectableScope.primaryFocusedId();
    final selectedIds = ref
        .read(selectionProvider)
        .map((identifier) => identifier.id)
        .toSet();
    final targetIds = <String>{
      if (primary == null || selectedIds.contains(primary.id)) ...selectedIds,
      if (primary != null) primary.id,
    };
    return {
      for (final element in data.elements)
        if (targetIds.contains(element.id.id)) element.id,
    };
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final overview = graph.framing == GraphFraming.overview;
    // What floats over the graph comes in from the edge of the page.
    final edge = PageRoom.of(context);
    // What lies over the bottom of the page hides what is there.
    final covered = PageCover.heightOf(context);
    final clear = Size(size.width, max(1, size.height - covered));
    final routes = useMemoized(GraphRoutes.new);
    final baseLayout = useMemoized(
      () => const GraphLayoutEngine().build(data: data, routes: routes),
      [data],
    );
    Matrix4 opening() => switch (baseLayout.bounds) {
      null => Matrix4.translationValues(size.width / 2, size.height / 2, 0),
      final bounds when overview => GraphViewportController.framing(
        bounds,
        clear,
        smallest: Graph.kGraphReadableScale,
      ),
      _ => GraphViewportController.opening(
        [for (final placed in baseLayout.placementsById.values) placed.bounds],
        clear,
        edge: edge,
      ),
    };
    final left = useMemoized(() {
      final left = GraphCamera.leftAt(context);
      final brought = GraphCamera.takeGoal(context);
      final among = [
        for (final id in brought) ?baseLayout.placementsById[id]?.bounds,
      ];
      if (among.isEmpty) return left;
      return GraphCamera(
        center: among.reduce((all, one) => all.expandToInclude(one)).center,
        scale: max(left?.scale ?? 1, Graph.kGraphReadableScale),
        selected: brought,
      );
    });
    final viewport = useGraphViewportController(
      tickerProvider: useSingleTickerProvider(),
      initialTransform: useMemoized(() => left?.over(clear) ?? opening()),
    )..still = MediaQuery.disableAnimationsOf(context);
    final interaction = useGraphInteractionController();
    final mode = ref.watch(currentInteractionModeProvider);
    useEffect(() {
      if (mode is! GraphMoveMode) interaction.resetKeyboardMovement();
      return null;
    }, [mode, interaction]);

    final holds =
        interaction.movingIds.isNotEmpty || interaction.resize != null;
    final target = useMemoized(
      () => !holds
          ? baseLayout
          : interaction.resize == null
          ? baseLayout.holding(interaction.movingIds, Offset.zero)
          : const GraphLayoutEngine().build(
              data: data,
              preview: interaction.preview,
              routes: routes,
            ),
      [baseLayout, interaction.movingIds, interaction.resize],
    );
    final letGo = useRef(const _LetGo());
    final layout = useGraphGlide(
      target,
      active: !holds,
      // It leaves from where the hand let it go.
      seen: (layout, next) => layout.movingIds.isEmpty
          ? layout.receiving(next, letGo.value.now)
          : layout.holding(layout.movingIds, interaction.releasedAt),
      duration: Duration(milliseconds: overview ? 520 : 340),
    );

    final viewerKey = useGlobalKey();
    final graphKey = useGlobalKey();
    final graphFocus = useFocusNode(
      debugLabel: "Graph",
      canRequestFocus: false,
      skipTraversal: true,
    );

    RenderBox? boxOf(GlobalKey key) =>
        switch (key.currentContext?.findRenderObject()) {
          final RenderBox box when box.attached && box.hasSize => box,
          _ => null,
        };
    Offset? toScene(Offset global) => boxOf(graphKey)?.globalToLocal(global);
    final viewId = View.of(context).viewId;
    bool contains(Offset global) {
      final box = boxOf(viewerKey);
      if (box == null ||
          !(Offset.zero & box.size).contains(box.globalToLocal(global))) {
        return false;
      }
      // While the page builds nothing has its place yet to ask for.
      if (SchedulerBinding.instance.schedulerPhase ==
          SchedulerPhase.persistentCallbacks) {
        return true;
      }
      // What opens over the graph takes the pointer away from it.
      final under = HitTestResult();
      WidgetsBinding.instance.hitTestInView(under, global, viewId);
      return under.path.any((it) => it.target == box);
    }

    // What a person carries here from elsewhere.
    final carried = Carrying.pointerOf(context);
    final aside = Carrying.asideOf(context);
    final takes = useValueNotifier(false);
    Map<GraphIdentifier, GraphGridRect>? arriving(Offset? global) {
      final at = global == null ? null : toScene(global);
      final arrivals = at == null ? null : graph.arrivals?.call();
      if (at == null || arrivals == null) return null;
      final cell = data.cellSize;
      letGo.value = _LetGo(
        at: SchedulerBinding.instance.currentSystemFrameTimeStamp,
        // It may still be on its way back to the hand when that lets go.
        aside: () => switch (aside?.call()) {
          final by? when by != Offset.zero =>
            (toScene(global! + by) ?? at) - (toScene(global) ?? at),
          _ => Offset.zero,
        },
        cards: arrivals
            .inHandAt(at / cell)
            .map(
              (id, card) =>
                  MapEntry(id, card.topLeft * cell & card.size * cell),
            ),
      );
      return arrivals.landingAt(at / cell, data);
    }

    final hold = _useHold(
      interaction,
      baseLayout,
      arriving: () => takes.value ? arriving(carried?.value) : const {},
      moves: [takes, viewport.transformation, ?carried],
    );

    void showAll() {
      if (baseLayout.bounds case final bounds?) viewport.showAll(bounds, clear);
    }

    Rect? focusedBounds() {
      if (SelectableScope.primaryFocusedId() case final id?) {
        return baseLayout.placementsById[GraphIdentifier(id.id)]?.bounds;
      }
      // What cannot be selected may still take the keyboard. Something beside
      // the graph can lie at the same place as a card that is out of sight.
      final focus = FocusManager.instance.primaryFocus;
      if (focus == null || !focus.ancestors.contains(graphFocus)) return null;
      final graph = boxOf(graphKey);
      final focused = focus.context?.findRenderObject();
      if (graph == null || focused is! RenderBox) return null;
      final at = graph.globalToLocal(focused.localToGlobal(Offset.zero));
      return baseLayout.placementsById.values
          .map((placed) => placed.bounds)
          .firstWhereOrNull(
            (bounds) => bounds.contains(at + focused.size.center(Offset.zero)),
          );
    }

    final latestFocused = useRef(focusedBounds)..value = focusedBounds;
    final latestSize = useRef(size);
    final latestClear = useRef(clear)..value = clear;
    // Where each hand presses the canvas now, which one on a trackpad and
    // fingers that are down together do nowhere. Nothing is pulled away below a
    // hand.
    final hands = useRef(<int, Offset?>{});
    void followFocused() => WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!context.mounted) return;
      final focused = latestFocused.value();
      if (focused == null) return;
      overview
          ? viewport.reveal(focused, latestClear.value)
          : viewport.lookAt(focused.center, latestClear.value, animate: true);
    });

    List<Rect> floating() => switch (boxOf(viewerKey)) {
      final box? => FloatsOver.placesOver(context, box),
      null => const [],
    };
    _useSize(context, viewport, latestSize, latestFocused, floating);
    _useCenterReport(context, viewport);
    _useCamera(context, ref, viewport, baseLayout, latestSize);
    _useSelectedInView(
      context,
      ref,
      viewport,
      baseLayout,
      latestClear,
      left,
      floating,
      hands,
    );
    // The light of a replay never goes out of sight. When a hand was on the
    // canvas, the next event comes into view again.
    final here = graph.trail?.here;
    useEffect(() {
      if (here == null) return null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final bounds = baseLayout.placementsById[here]?.bounds;
        if (!context.mounted || bounds == null || hands.value.isNotEmpty) {
          return;
        }
        viewport
          ..kept = null
          ..reveal(
            bounds,
            latestClear.value,
            animate: !MediaQuery.disableAnimationsOf(context),
          );
      });
      return null;
    }, [here, covered]);
    // Over the graph it shows by itself, as long as it is still there.
    bool showsDragged(Offset global) =>
        data.keyedElements.containsKey(
          interaction.value?.payload.value.graphId,
        ) &&
        contains(global);
    _useDragContainment(interaction, showsDragged);
    _useDragged(interaction, showsDragged);

    // It is built first when it was too far away.
    final goal = useState<GraphIdentifier?>(null);
    void stepTo(GraphIdentifier id) {
      goal.value = id;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted || goal.value != id) return;
        SelectableScope.focusWithin(graphFocus, id.id);
        goal.value = null;
      });
      WidgetsBinding.instance.ensureVisualUpdate();
    }

    final latestStep = useRef(stepTo)..value = stepTo;
    useEffect(() {
      final guide = graph.guide;
      if (guide == null) return null;
      void go() => latestStep.value(guide._goal);

      guide.addListener(go);
      return () => guide.removeListener(go);
    }, [graph.guide]);

    final focusedId = useState(SelectableScope.primaryFocusedId()?.id);
    // What a person clicks stays where it is.
    final ignoreCentering = useRef(<FocusNode>{});
    useEffect(() {
      void onFocusChange() {
        final primaryFocus = FocusManager.instance.primaryFocus;
        focusedId.value = SelectableScope.primaryFocusedId()?.id;
        if (primaryFocus == null) return;
        if (ignoreCentering.value.remove(primaryFocus)) return;
        followFocused();
      }

      FocusManager.instance.addListener(onFocusChange);
      return () => FocusManager.instance.removeListener(onFocusChange);
    }, [viewport]);

    final box = useState<Rect?>(null);
    final hovered = useState<GraphIdentifier?>(null);
    final selected = {
      for (final id in ref.watch(selectionProvider)) GraphIdentifier(id.id),
    };
    final linking = holds || box.value != null ? null : graph.linking;
    final line = useState<GraphPointedLine?>(null);
    final draft = useState<GraphLinkDraft?>(null);
    final light = _useLight(
      context,
      GraphLight(
        elements: switch (draft.value) {
          _? => const {},
          _ when holds => interaction.movingIds,
          _ when box.value != null => selected,
          _ => {?hovered.value, if (hovered.value == null) ...selected},
        },
        edge: draft.value?.line?.id ?? line.value?.id,
        selected: selected,
        open: switch (draft.value) {
          final draft? => {draft.outlet.element, ...draft.targets},
          null => switch (graph.trail) {
            // A trail that lights nothing leaves the page as it is.
            final trail? when !holds && !trail.isEmpty =>
              trail.elements.keys.toSet(),
            _ => null,
          },
        },
        trail: draft.value == null ? graph.trail?.lines ?? const {} : const {},
      ),
    );

    // Where a person is, for the lines they follow from there.
    final standsOn = switch (GraphIdentifier(focusedId.value ?? "")) {
      final id when data.keyedElements.containsKey(id) => id,
      _ when selected.length == 1 => selected.single,
      _ => null,
    };

    /// Whether a person works with it, who does not wait for it to land.
    bool isUsed(GraphIdentifier id) =>
        selected.contains(id) || focusedId.value == id.id || goal.value == id;
    final walk = useMemoized(GraphWalk.new);
    void go(GraphIdentifier to) {
      if (standsOn case final from?) walk.went(from, to);
      line.value = null;
      stepTo(to);
    }

    VoidCallback? follow({required bool back}) {
      final from = standsOn;
      if (from == null ||
          !data.edges.any((it) => (back ? it.target : it.source) == from)) {
        return null;
      }
      return () {
        final to = back
            ? walk.back(from, data.edges)
            : walk.onward(from, data.edges);
        if (to != null) stepTo(to);
      };
    }

    void drawLine(GraphOutlet outlet, Offset global, {GraphEdge? line}) {
      final at = toScene(global);
      final linking = graph.linking;
      if (at == null || linking == null) return;
      final targets = draft.value?.targets ?? linking.targetsOf(outlet);
      draft.value = GraphLinkDraft(
        outlet: outlet,
        line: line,
        targets: targets,
        pointer: at,
        target: _elementAt(baseLayout, at, among: targets)?.id,
      );
    }

    void releaseLine({required bool cancelled}) {
      // The graph may have gone together with the handle.
      if (!context.mounted) return;
      final drawn = draft.value;
      draft.value = null;
      line.value = null;
      final linking = graph.linking;
      if (cancelled || drawn == null || linking == null) return;
      final taken = drawn.line;
      if (drawn.target case final target?) {
        if (taken == null) return linking.connect(drawn.outlet, target);
        if (taken.target != target) linking.reroute(taken, target);
        return;
      }
      // On an element that does not take it, letting go changes nothing.
      if (_elementAt(baseLayout, drawn.pointer) != null) return;
      if (taken != null) return linking.cut(taken);
      if (linking.create case final create?) {
        // The line stays until it is known what comes at its end.
        draft.value = drawn;
        unawaited(
          create(
            context,
            drawn.outlet,
            drawn.pointer / data.cellSize,
          ).whenComplete(() {
            if (context.mounted && draft.value == drawn) draft.value = null;
          }),
        );
      }
    }

    GraphPlacedEdge? lineAt(Offset global) {
      final at = toScene(global);
      if (at == null || linking == null) return null;
      if (viewport.scale < GraphLinkTools.smallest) return null;
      final near = 9 / viewport.scale;
      return layout
          .edgesFor(
            const [],
            viewport: Rect.fromCircle(center: at, radius: near),
          )
          .where((it) => it.distanceTo(at) <= near)
          .sortedBy<num>((it) => it.distanceTo(at))
          .firstOrNull;
    }

    // It stays a moment, so a hand can go from the line to its tools.
    final leaving = useRef<Timer?>(null);
    useEffect(
      () =>
          () => leaving.value?.cancel(),
      const [],
    );
    void pointAtLine(String? id, {Offset? at}) {
      leaving.value?.cancel();
      if (id != null) {
        final before = line.value;
        // Its tools stay where they are until the hand is far along the line.
        if (before?.id != id ||
            at != null && (at - before!.at).distance * viewport.scale > 180) {
          line.value = GraphPointedLine(id: id, at: at ?? Offset.zero);
        }
      } else if (line.value != null) {
        leaving.value = Timer(const Duration(milliseconds: 260), () {
          if (context.mounted) line.value = null;
        });
      }
    }

    // Where a pointer was put down when what it does is the graph's. A
    // recognizer of its own for the click would hold back every drag of the
    // ground until it is sure.
    final pressed = useRef<Offset?>(null);
    // A box begins on the scene, so it stays there while the view moves.
    final boxStart = useRef<Offset?>(null);
    // A box drawn on a carrier means what lies there, so it takes the carrier
    // only when all of it is in the box.
    bool boxes(Rect area, GraphPlacedElement placed) => placed.element.carries
        ? area.expandToInclude(placed.bounds) == area
        : placed.bounds.overlaps(area);
    // The mouse comes over the graph before it presses, so the viewer knows in
    // time that it may not move along with a box.
    final byMouse = useState(false);
    bool draws() => byMouse.value && graph.selectableFor != null;
    List<GraphPlacedElement> boxed() => switch (box.value) {
      final area? => [
        for (final placed in baseLayout.placementsById.values)
          if (placed.element.takesFocus && boxes(area, placed)) placed,
      ],
      null => const [],
    };

    void pressGround(Offset at) {
      // A finger has no pointer that shows the tools of a line.
      if (lineAt(at) case final touched?) {
        return pointAtLine(touched.edge.id, at: toScene(at));
      }
      if (line.value != null) line.value = null;
      if (ref.read(selectionProvider).isEmpty) return showAll();
      ref.read(selectionProvider.notifier).clear();
    }

    void finishBox() {
      final touched = boxed();
      box.value = boxStart.value = null;
      ref.read(selectionProvider.notifier).takeBox([
        for (final placed in touched) graph.selectableFor!(placed.id),
      ]);
    }

    void onSignal(PointerSignalEvent signal) {
      final viewer = boxOf(viewerKey);
      if (viewer == null || signal is! PointerScrollEvent) return;
      // A trackpad moves the view itself.
      if (signal.kind == PointerDeviceKind.trackpad &&
          !HeldCommands.zoomWithWheel.isHeld) {
        return;
      }
      GestureBinding.instance.pointerSignalResolver.register(signal, (_) {
        final by = signal.scrollDelta;
        if (HeldCommands.biggerSteps.isHeld || by.dy == 0) {
          return viewport.pan(Offset(-(by.dx == 0 ? by.dy : by.dx), 0));
        }
        viewport.zoomAt(
          viewer.globalToLocal(signal.position),
          exp(-clampDouble(by.dy, -160, 160) / 340),
          duration: const Duration(milliseconds: 130),
        );
      });
    }

    final dragStart = useRef<Offset?>(null);
    final lastDrag = useRef<Offset?>(null);
    void followDrag() {
      final at = lastDrag.value;
      final start = dragStart.value;
      if (at == null || start == null) return;
      if (toScene(at) case final scene?) interaction.updateMove(scene - start);
    }

    // What comes from elsewhere moves the view as well.
    bool? dragInside() => switch ((interaction.value, carried?.value)) {
      (final drag?, _) => drag.inside,
      (null, final at?) => contains(at),
      _ => null,
    };
    bool nearEdge(Offset at) => switch (boxOf(viewerKey)) {
      final box? =>
        !(Offset.zero & box.size)
            .deflate(_edge)
            .contains(box.globalToLocal(at)),
      null => false,
    };
    _usePanAtEdge(
      viewport,
      boxOf,
      viewerKey,
      // What it hovers can take the element, but the edge still counts.
      () => switch ((interaction.value, carried?.value)) {
        (GraphDragSession(inside: true, :final payload), _) => payload.pointer,
        (null, final at?) when nearEdge(at) && contains(at) => at,
        _ => null,
      },
      followDrag,
      carried,
    );
    _useWayBack(viewport, dragInside, [interaction, ?carried]);
    void leaveDrag() => dragStart.value = lastDrag.value = null;

    bool updateDrag(
      DragTargetDetails<GraphDragPayload<GraphDragData>> details,
    ) {
      final offered = details.data;
      final at = details.offset + offered.anchor;
      final placed = target.placementsById[offered.value.graphId];
      // It may have been away, on another page or out of sight. Something else
      // is told to move here as well.
      if (interaction.value == null && placed != null) {
        interaction.beginDrag(offered, at, inside: true);
      }
      if (!interaction.ownsDrag(offered)) return false;
      if (placed == null || boxOf(graphKey) == null) {
        leaveDrag();
        interaction.cancelMove();
        return false;
      }
      if (interaction.movingIds.isEmpty) {
        final size = placed.bounds.size;
        dragStart.value =
            placed.position + offered.grip.scale(size.width, size.height);
        interaction.beginMove(
          data: data,
          origin: placed.id,
          selectedIds: selected,
        );
      }
      lastDrag.value = at;
      followDrag();
      return true;
    }

    void tidy() {
      final chosen = _selectedIds(ref);
      final changes = graphTidied(
        data,
        only: chosen.length > 1 ? chosen : null,
      );
      if (changes.isNotEmpty) graph.onElementsMoved!(changes);
    }

    final marks = GraphMarks(
      pointed: hovered.value ?? (selected.length == 1 ? selected.first : null),
      resized: layout.placementsById[interaction.resize?.id]?.bounds,
      draft: switch (draft.value) {
        final draft? => _draftPath(baseLayout, draft),
        null => null,
      },
      touched: {for (final placed in boxed()) placed.id, ?draft.value?.target},
    );

    final built = _useBuilt();
    final detail = _useDetail(context, viewport);
    final (:trail, film: filmed) = _useFilm(context, graph.trail);
    Color on(Color plain, Color film) => Color.lerp(plain, film, filmed)!;
    final style = GraphSurfaceStyle(
      dot: on(
        Color.alphaBlend(
          // Somebody works along the dots of a canvas. In an overview they only
          // show that it moves.
          Colors.grey.withValues(alpha: overview ? 0.22 : 0.4),
          Surface.colorOf(context),
        ),
        Color.lerp(FilmColors.plate, FilmColors.faint, 0.45)!,
      ),
      ground: on(Surface.colorOf(context), FilmColors.plate),
      light: on(context.colors.selection, FilmColors.glow),
      shadow: context.colors.shadow,
      label: context.theme.textTheme.labelMedium!.copyWith(
        color: on(context.colors.contentPrimary, FilmColors.bone),
      ),
    );

    Widget canvas = InteractiveViewer.builder(
      key: viewerKey,
      boundaryMargin: const EdgeInsets.all(double.infinity),
      alignment: Alignment.center,
      minScale: Graph.kGraphMinScale,
      maxScale: Graph.kGraphMaxScale,
      // The wheel is answered here, where its steps run into each other.
      scaleFactor: double.infinity,
      panEnabled: !draws(),
      transformationController: viewport.transformation,
      onInteractionStart: (_) {
        viewport.hold();
        final at = pressed.value = hands.value.values.lastOrNull;
        if (at != null && draws()) {
          boxStart.value = toScene(at);
        }
      },
      // What arrives during the gesture does not take the canvas over either.
      onInteractionUpdate: (_) => viewport.hold(),
      onInteractionEnd: (_) {
        if (box.value != null) return finishBox();
        boxStart.value = null;
        final at = pressed.value;
        if (at == null) return;
        pressed.value = null;
        pressGround(at);
      },
      builder: (context, quad) {
        final area = Rect.fromLTRB(
          quad.point0.x,
          quad.point0.y,
          quad.point2.x,
          quad.point2.y,
        );
        return GraphDragTargetSurface(
          viewport: area,
          enabled: graph.onElementsMoved != null,
          dragState: interaction.dragState,
          onSignal: onSignal,
          graph: GraphDrag(
            controller: interaction,
            containsGlobalPosition: contains,
            child: Actions(
              actions: _actions(
                context,
                ref,
                interaction,
                baseLayout,
                stepTo,
                followFocused,
                ignoreCentering.value,
              ),
              child: Focus(
                focusNode: graphFocus,
                includeSemantics: false,
                child: GraphSurface(
                  key: graphKey,
                  layout: layout,
                  hold: hold,
                  viewport: area,
                  scale: viewport.scale,
                  style: style,
                  light: light,
                  detail: detail,
                  marks: marks,
                  trail: trail,
                  film: filmed,
                  visibleElements: built.visible(
                    layout,
                    area,
                    retained: {
                      ?SelectableScope.primaryFocusedId()?.id,
                      ?goal.value?.id,
                      for (final id in interaction.movingIds) id.id,
                    },
                  ),
                  buildChild: (placed) => built.widget(
                    placed,
                    // A new graph can answer in another way.
                    [
                      data,
                      interaction.movingIds.contains(placed.id),
                      isUsed(placed.id),
                    ],
                    () => _item(
                      placed,
                      interaction,
                      hovered,
                      carrier: layout.carrierOf(placed),
                      used: isUsed(placed.id),
                    ),
                  ),
                ),
              ),
            ),
          ),
          dragTarget: DragTarget<GraphDragPayload<GraphDragData>>(
            // Flutter asks this before onDragStarted. Ready admission has no
            // effects.
            onWillAcceptWithDetails: (details) =>
                details.data.canHover &&
                layout.placementsById.containsKey(details.data.value.graphId),
            onMove: updateDrag,
            onLeave: (offered) {
              if (offered == null || !interaction.ownsDrag(offered)) return;
              leaveDrag();
              interaction.cancelMove();
            },
            onAcceptWithDetails: (details) {
              if (!updateDrag(details) || !details.data.claim()) return;
              leaveDrag();
              final changes = interaction.finishMove(data);
              if (changes.isNotEmpty) graph.onElementsMoved!(changes);
            },
            builder: (_, _, _) => const SizedBox.expand(),
          ),
        );
      },
    );

    // Another hand ends the gesture of the first, which is no click then.
    void pressNowhere() {
      hands.value.updateAll((_, _) => null);
      pressed.value = null;
    }

    void uses(PointerEvent event) =>
        byMouse.value = event.kind == PointerDeviceKind.mouse;
    canvas = Listener(
      onPointerPanZoomStart: (start) {
        uses(start);
        pressNowhere();
        hands.value[start.pointer] = null;
      },
      onPointerPanZoomEnd: (end) => hands.value.remove(end.pointer),
      onPointerHover: (hover) {
        uses(hover);
        pointAtLine(
          hovered.value == null ? lineAt(hover.position)?.edge.id : null,
          at: toScene(hover.position),
        );
      },
      onPointerDown: (down) {
        uses(down);
        if (hands.value.isEmpty) {
          hands.value[down.pointer] = down.position;
        } else {
          pressNowhere();
          hands.value[down.pointer] = null;
        }
        // What a press on the map just started goes on.
        if (viewport.kept != null) viewport.hold();
      },
      onPointerMove: (move) {
        final from = pressed.value;
        final start = boxStart.value;
        // A hand that shakes a little only clicks.
        final slop = start == null ? kTouchSlop / 2 : 4;
        if (from != null && (move.position - from).distance > slop) {
          pressed.value = null;
        }
        if (start == null || pressed.value != null) return;
        if (toScene(move.position) case final at?) {
          box.value = Rect.fromPoints(start, at);
        }
      },
      onPointerUp: (up) => hands.value.remove(up.pointer),
      onPointerCancel: (cancel) {
        hands.value.remove(cancel.pointer);
        pressed.value = boxStart.value = box.value = null;
      },
      child: canvas,
    );
    canvas = MovesByHand(
      onMove: viewport.pan,
      onLetGo: viewport.roll,
      child: canvas,
    );

    Offset? landingAt(Offset global) => switch (toScene(global)) {
      final at? =>
        arriving(global)?.values.graphBounds?.center ?? at / data.cellSize,
      null => null,
    };
    final middle = size.center(Offset.zero);
    void zoom(double by) => viewport.zoomAt(middle, by);
    final editable = graph.onElementsMoved != null;
    final latestTools = useRef((showAll: showAll, zoom: zoom, tidy: tidy))
      ..value = (showAll: showAll, zoom: zoom, tidy: tidy);
    final fits = size.width >= GraphToolbar.narrowest;
    // It stays the same one while a person holds something.
    final toolbar = useMemoized(
      () => GraphToolbar(
        viewport: viewport,
        onZoom: (by) => latestTools.value.zoom(by),
        onShowAll: () => latestTools.value.showAll(),
        onTidyUp: editable ? () => latestTools.value.tidy() : null,
        tidiesSelection: selected.length > 1,
        fits: fits,
      ),
      [viewport, editable, selected.length > 1, fits],
    );

    final noteSizes = useValueNotifier(const <GraphIdentifier, Size>{});
    final noted = [
      if (graph.noteOf case final noteOf? when !holds)
        for (final id
            in graph.trail?.elements.keys ?? const <GraphIdentifier>[])
          if (layout.placementsById[id] case final placed?)
            if (noteOf(context, id) != null) placed,
    ];
    List<Rect> worksWith() => [
      for (final id in holds ? interaction.movingIds : selected)
        ?baseLayout.placementsById[id]?.bounds,
      for (final placed in noted)
        if (noteSizes.value[placed.id] case final size?)
          GraphTrailNotes.placeOf(placed, size),
    ];
    // What stands on the film is as dark as the film.
    final plain = Theme.of(context);
    final dark = useMemoized(() {
      if (filmed == 0 || plain.brightness == Brightness.dark) return plain;
      final dark = buildTheme(Brightness.dark);
      // As the one of the context is, or the two could not be mixed.
      return ThemeData.localize(
        dark,
        dark.typography.geometryThemeFor(ScriptCategory.englishLike),
      );
    }, [filmed == 0, plain]);
    final onFilm = switch (filmed) {
      0 => plain,
      1 => dark,
      _ => ThemeData.lerp(plain, dark, filmed),
    };
    Widget corner(Size area, Widget child) => GraphCorner(
      viewport: viewport,
      size: clear,
      area: Size(area.width + edge.left, area.height + edge.bottom),
      cards: worksWith,
      hand: holds ? interaction.hand : null,
      sizes: noteSizes,
      child: Padding(
        padding: EdgeInsets.only(left: edge.left, bottom: edge.bottom),
        child: StaysAbove(
          child: Theme(data: onFilm, child: child),
        ),
      ),
    );

    final graphView = ManagedActionSet(
      shortcuts: buildGraphShortcuts(
        canMove: editable,
        canResize: graph.onElementsResized != null,
        currentMode: mode,
        activateMoveMode: () {
          ref
              .read(currentInteractionModeProvider.notifier)
              .setMode(GraphMoveMode());
          followFocused();
        },
        activateResizeMode: () {
          ref
              .read(currentInteractionModeProvider.notifier)
              .setMode(GraphResizeMode());
          followFocused();
        },
        zoomIn: () => zoom(1.25),
        zoomOut: () => zoom(1 / 1.25),
        showAll: showAll,
        showSelection: () {
          final chosen = [
            for (final id in _selectedIds(ref))
              ?baseLayout.placementsById[id]?.bounds,
          ];
          if (chosen.isEmpty) return showAll();
          viewport.showAll(
            chosen.reduce((all, one) => all.expandToInclude(one)),
            clear,
          );
        },
        tidyUp: editable ? tidy : null,
        followLine: follow(back: false),
        followLineBack: follow(back: true),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          graph.canvasBuilder?.call(
                context,
                GraphGround(landingAt: landingAt, takes: takes),
                canvas,
              ) ??
              canvas,
          ListenableBuilder(
            listenable: viewport.transformation,
            builder: (context, _) => SelectionBox(
              box: switch (box.value) {
                final area? => MatrixUtils.transformRect(
                  viewport.transformation.value,
                  area,
                ),
                null => null,
              },
            ),
          ),
          GraphTrailLight(
            trail: trail,
            film: filmed,
            layout: layout,
            viewport: viewport,
          ),
          if (graph.noteOf case final noteOf? when !holds)
            GraphTrailNotes(
              trail: graph.trail,
              film: filmed,
              layout: layout,
              viewport: viewport,
              noteOf: noteOf,
              sizes: noteSizes,
            ),
          if (!overview && !holds && draft.value == null)
            GraphSignposts(
              viewport: viewport,
              layout: layout,
              from: standsOn,
              onGo: go,
            ),
          GraphEdgeHandles(
            // What stands before it goes while something is dragged. A handle
            // that begins anew then would lose what is held over it.
            key: const ValueKey("handles"),
            viewport: viewport,
            layout: layout,
            hold: hold,
            onPoint: (line) => pointAtLine(line?.edge.id, at: line?.ownMiddle),
          ),
          if (linking != null)
            GraphLinkTools(
              viewport: viewport,
              layout: layout,
              linking: linking,
              element:
                  hovered.value ??
                  (selected.length == 1 ? selected.single : null),
              line: line.value,
              draft: draft.value,
              onHoverElement: (id) => hovered.value = id,
              onHoverLine: pointAtLine,
              onDraft: drawLine,
              onRelease: releaseLine,
              onGo: go,
            ),
          corner(
            GraphCorner.map,
            GraphMinimap(
              layout: layout,
              viewport: viewport,
              size: clear,
              hold: hold,
              above: overview ? 0 : GraphToolbar.height,
              trail: trail,
              film: filmed,
            ),
          ),
          if (!overview && data.elements.isNotEmpty)
            corner(GraphCorner.bar, toolbar),
        ],
      ),
    );
    return Carrying(
      carries: interaction.value != null || Carrying.of(context),
      child: graphView,
    );
  }

  static GraphPlacedElement? _elementAt(
    GraphLayoutResult layout,
    Offset at, {
    Set<GraphIdentifier>? among,
  }) => layout.paintOrder.reversed.firstWhereOrNull(
    (placed) =>
        placed.element.blocks &&
        // A line only has to come near, but it must not cover its own start.
        placed.bounds.inflate(among == null ? 0 : 14).contains(at) &&
        (among?.contains(placed.id) ?? true),
  );

  /// The line to where the pointer is, or into what it would lead to.
  static List<Offset> _draftPath(
    GraphLayoutResult layout,
    GraphLinkDraft draft,
  ) {
    final from = layout.placementsById[draft.outlet.element];
    if (from == null) return const [];
    final start = Offset(
      from.bounds.right,
      from.bounds.top + from.bounds.height * draft.outlet.at,
    );
    final to = layout.placementsById[draft.target]?.bounds;
    return GraphRouter(clearance: layout.data.cellSize / 2).route(
      from: GraphLineEnd(start, EdgeSide.right),
      to: GraphLineEnd(to?.centerLeft ?? draft.pointer, EdgeSide.left),
      obstacles: [from.bounds, ?to],
    );
  }

  /// The [data] is that of now, as a hand can take what it moved before.
  static Map<GraphIdentifier, Rect> _slots(
    GraphData data,
    (int, int) delta,
    Set<GraphIdentifier> moving,
  ) => {
    for (final id in moving)
      if (data.keyedElements[id] case final element? when element.takesFocus)
        id: Rect.fromLTWH(
          (element.x + delta.$1) * data.cellSize,
          (element.y + delta.$2) * data.cellSize,
          element.width * data.cellSize,
          element.height * data.cellSize,
        ),
  };

  Widget _item(
    GraphPlacedElement placed,
    GraphInteractionController interaction,
    ValueNotifier<GraphIdentifier?> hovered, {
    required GraphPlacedElement? carrier,
    required bool used,
  }) {
    final element = placed.element;
    final stays = data.keyedElements.containsKey(element.id);
    final coming = stays && placed.presence < 1 ? placed.presence : null;
    // What is new on something that stands lands by itself.
    final host = coming != null && carrier?.presence == 1 ? null : carrier;
    Widget child = Builder(builder: element.builder);
    if (graph.onElementsResized case final commit?) {
      child = ResizableElement(
        element: element,
        cellSize: data.cellSize,
        onResizeStart: interaction.beginResize,
        onResizeUpdate: interaction.updateResize,
        onResizeEnd: (id, width, height) {
          interaction.updateResize(id, width, height);
          final change = interaction.finishResize();
          if (change != null) commit([change]);
        },
        onResizeCancel: interaction.cancelResize,
        child: child,
      );
    }
    return IgnorePointer(
      ignoring: interaction.movingIds.contains(element.id) || !stays,
      child: MouseRegion(
        opaque: false,
        hitTestBehavior: HitTestBehavior.deferToChild,
        onEnter: (_) {
          if (element.takesFocus) hovered.value = element.id;
        },
        onExit: (_) {
          if (hovered.value == element.id) hovered.value = null;
        },
        // The ground of the graph takes what no item does, and an item is one
        // up to its edge.
        child: GestureDetector(
          excludeFromSemantics: true,
          onTap: element.takesFocus ? () {} : null,
          child: Lands(
            along: (host ?? placed).id,
            within: host?.bounds.shift(-placed.position),
            // Words only, or a part that lies flat on another one, cast none.
            shape: carrier != null || !element.blocks
                ? null
                : element.sketch?.shape ??
                      const RoundedRectangleBorder(
                        borderRadius: BorderRadius.all(Radius.circular(10)),
                      ),
            taken: used,
            coming: coming,
            // What goes only fades.
            child: RepaintBoundary(
              child: Opacity(
                opacity: stays ? 1 : placed.presence,
                child: child,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Map<Type, Action<Intent>> _actions(
    BuildContext context,
    WidgetRef ref,
    GraphInteractionController interaction,
    GraphLayoutResult layout,
    void Function(GraphIdentifier id) stepTo,
    VoidCallback followFocused,
    Set<FocusNode> ignoreCentering,
  ) => {
    DirectionalFocusIntent: CallbackAction<DirectionalFocusIntent>(
      onInvoke: (intent) => _step(context, intent, layout, stepTo),
    ),
    SelectedSelectorIntent: CallbackAction<SelectedSelectorIntent>(
      onInvoke: (intent) {
        if (intent.throughTap) ignoreCentering.add(intent.focusNode);
        return null;
      },
    ),
    GraphMoveIntent: CallbackAction<GraphMoveIntent>(
      onInvoke: (intent) {
        final (dx, dy) = _delta(intent.direction);
        final changes = interaction.moveSelection(
          data: data,
          ids: _selectedIds(ref),
          dx: dx,
          dy: dy,
        );
        if (changes.isEmpty) return null;
        graph.onElementsMoved!(changes);
        followFocused();
        return null;
      },
    ),
    GraphResizeIntent: CallbackAction<GraphResizeIntent>(
      onInvoke: (intent) {
        final (dw, dh) = _delta(intent.direction);
        final changes = interaction.resizeSelection(
          data: data,
          ids: _selectedIds(ref),
          dw: dw,
          dh: dh,
        );
        if (changes.isEmpty) return null;
        graph.onElementsResized!(changes);
        followFocused();
        return null;
      },
    ),
  };

  /// Goes to the neighbour in the graph, or leaves it where it ends.
  Object? _step(
    BuildContext context,
    DirectionalFocusIntent intent,
    GraphLayoutResult layout,
    void Function(GraphIdentifier id) stepTo,
  ) {
    final from = SelectableScope.primaryFocusedId();
    final next = from == null
        ? null
        : graphNeighbor(layout, GraphIdentifier(from.id), intent.direction);
    if (next == null) return Actions.maybeInvoke(context, intent);
    stepTo(next);
    return null;
  }

  /// Keeps what a person looks at when the place of the graph changes.
  void _useSize(
    BuildContext context,
    GraphViewportController viewport,
    ObjectRef<Size> latest,
    ObjectRef<Rect? Function()> focused,
    List<Rect> Function() floating,
  ) {
    if (latest.value == size) return;
    final change = Offset(
      size.width - latest.value.width,
      size.height - latest.value.height,
    );
    latest.value = size;
    // The controller notifies the viewer, which cannot rebuild during this
    // layout.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!context.mounted) return;
      if (graph.framing == GraphFraming.centered) {
        viewport.keepCenter(sizeChange: change);
        if (viewport.kept case final kept?) {
          // The edge that comes in pushes it along, unless it is still on its
          // way. Then it only goes somewhere else.
          viewport.reveal(
            kept,
            latest.value,
            animate: viewport.moving,
            beside: floating(),
          );
        }
      } else if (viewport.kept ?? focused.value() case final target?) {
        // The edge that comes in pushes it along.
        viewport.reveal(
          target,
          latest.value,
          animate: viewport.moving,
          beside: floating(),
        );
      }
    });
  }

  /// Remembers how the graph is left.
  void _useCamera(
    BuildContext context,
    WidgetRef ref,
    GraphViewportController viewport,
    GraphLayoutResult layout,
    ObjectRef<Size> size,
  ) {
    void remember() => GraphCamera(
      center: viewport.visible(size.value).center,
      scale: viewport.scale,
      selected: {
        for (final id in ref.read(selectionProvider)) GraphIdentifier(id.id),
      },
    ).leave(context);
    useEffect(() {
      viewport.transformation.addListener(remember);
      return () => viewport.transformation.removeListener(remember);
    }, [viewport]);
    ref.listen(selectionProvider, (_, chosen) {
      if (chosen.any(
        (it) => layout.placementsById.containsKey(GraphIdentifier(it.id)),
      )) {
        remember();
      }
    });
  }

  /// Brings the one element that is selected wholly into the free part of the
  /// view, and keeps it there while what belongs to it opens beside it. An area
  /// only comes when none of it is in sight. What was selected when the graph
  /// was left stays where it was.
  void _useSelectedInView(
    BuildContext context,
    WidgetRef ref,
    GraphViewportController viewport,
    GraphLayoutResult layout,
    ObjectRef<Size> size,
    GraphCamera? left,
    List<Rect> Function() floating,
    ObjectRef<Map<int, Offset?>> hands,
  ) {
    // An element that somebody just made can be selected before it is here, but
    // comes shortly after. What comes later was made by somebody else.
    const together = Duration(seconds: 1);
    Duration now() => SchedulerBinding.instance.currentSystemFrameTimeStamp;
    final known = useRef(left?.selected ?? const <GraphIdentifier>{});
    final awaited = useRef<(GraphIdentifier, Duration)?>(null);
    final latest = useRef(layout)..value = layout;
    GraphIdentifier? chosen() => switch (ref.read(selectionProvider).toList()) {
      [final one] => GraphIdentifier(one.id),
      _ => null,
    };

    void follow() {
      // Check visibility against the viewport as it stood when the selection
      // changed; with reduced motion a pane opening beside the graph shrinks
      // size in the same frame, and _useSize adjusts for that shrink right
      // after this callback.
      final before = size.value;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        // A hand on the canvas has it for itself.
        if (!context.mounted || hands.value.isNotEmpty) return;
        final id = chosen();
        if (id == null) return;
        final placed = latest.value.placementsById[id];
        if (placed == null) {
          awaited.value = (id, now());
          return;
        }
        // What is out of sight comes to the middle, where the eye finds it at
        // once. What a person sees moves no further than it has to, and an area
        // not at all, because a person works on what lies on it.
        final inSight = viewport.visible(before).overlaps(placed.bounds);
        if (inSight && placed.element.carries) return;
        if (!inSight) {
          viewport.lookAt(placed.bounds.center, before, animate: true);
        }
        viewport.keepInView(placed.bounds, before, beside: floating());
      });
    }

    if (awaited.value case (final id, final since)
        when layout.placementsById.containsKey(id)) {
      awaited.value = null;
      if (now() - since <= together) follow();
    }
    // It may have been moved since.
    if (viewport.kept != null) {
      viewport.kept = layout.placementsById[chosen()]?.bounds;
    }
    ref.listen(selectionProvider, (_, _) {
      viewport.kept = null;
      awaited.value = null;
      final id = chosen();
      if (id == null) return;
      final wasThere = known.value.contains(id);
      if (layout.placementsById.containsKey(id)) known.value = const {};
      if (!wasThere) follow();
    });
  }

  void _useCenterReport(
    BuildContext context,
    GraphViewportController viewport,
  ) {
    final latest = useRef(graph.onViewportCenterChanged)
      ..value = graph.onViewportCenterChanged;
    final latestSize = useRef(size)..value = size;
    final cellSize = useRef(data.cellSize)..value = data.cellSize;
    final reported = useRef<Offset?>(null);
    useEffect(() {
      var scheduled = false;
      var gone = false;
      void report() {
        if (latest.value == null || scheduled) return;
        scheduled = true;
        WidgetsBinding.instance
          ..addPostFrameCallback((_) {
            scheduled = false;
            if (gone) return;
            final center =
                viewport.visible(latestSize.value).center / cellSize.value;
            if (!center.dx.isFinite || !center.dy.isFinite) return;
            final before = reported.value;
            if (before != null && (before - center).distanceSquared < 1e-12) {
              return;
            }
            reported.value = center;
            latest.value?.call(center);
          })
          ..ensureVisualUpdate();
      }

      viewport.transformation.addListener(report);
      report();
      return () {
        gone = true;
        viewport.transformation.removeListener(report);
        latest.value?.call(null);
      };
    }, [viewport]);
    useEffect(() {
      if (reported.value == null) return null;
      // Another size moves the middle, also when the scene stays in place.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted) return;
        final center = viewport.visible(size).center / data.cellSize;
        if (center == reported.value) return;
        reported.value = center;
        latest.value?.call(center);
      });
      return null;
    }, [size]);
  }

  /// Where the hand is, with the place a drop would lead to. What is [arriving]
  /// stays in the hand itself, and only its place shows.
  ValueListenable<GraphHold> _useHold(
    GraphInteractionController interaction,
    GraphLayoutResult base, {
    required Map<GraphIdentifier, GraphGridRect>? Function() arriving,
    required List<Listenable> moves,
  }) {
    final hold = useValueNotifier(GraphHold.none);
    final cells = useRef<(int, int)?>(null);
    final latest = useRef(base)..value = base;
    final glow = useGroundGlow(hold);
    final latestArriving = useRef(arriving)..value = arriving;
    GraphHold holding(
      Map<GraphIdentifier, Rect> slots, {
      Offset by = Offset.zero,
      Set<GraphIdentifier> except = const {},
    }) => GraphHold(
      by: by,
      slots: slots,
      guides: slots.length == 1
          ? graphGuides(latest.value, slots.values.single, except: except)
          : const [],
      grounds: hold.value.grounds,
    );
    useEffect(() {
      void follow() {
        final moving = interaction.movingIds;
        final layout = latest.value;
        if (moving.isEmpty) {
          cells.value = null;
          glow(const {});
          // It was let go here, and its place shows until it stands there.
          final brought = latestArriving.value();
          if (brought == null) return;
          final cell = layout.data.cellSize;
          final slots = {
            for (final MapEntry(key: id, value: card) in brought.entries)
              id: Rect.fromLTWH(
                card.x * cell,
                card.y * cell,
                card.width * cell,
                card.height * cell,
              ),
          };
          if (!mapEquals(slots, hold.value.slots) || slots.isEmpty) {
            hold.value = slots.isEmpty
                ? GraphHold(grounds: hold.value.grounds)
                : holding(slots);
          }
          return;
        }
        final by = interaction.moveOffset;
        final now = interaction.moveDelta(layout.data.cellSize);
        if (now == cells.value) {
          hold.value = hold.value.copyWith(by: by);
          return;
        }
        cells.value = now;
        final landing = interaction.landing(layout.data);
        final slots = _slots(layout.data, landing, moving);
        hold.value = holding(slots, by: by, except: moving);
        glow(GraphCarriers(layout.data.elements).grounds(moving, landing));
      }

      final all = Listenable.merge([interaction, interaction.hand, ...moves])
        ..addListener(follow);
      return () => all.removeListener(follow);
    }, [interaction, ...moves]);
    return hold;
  }

  /// Hears where the pointer of a drag is, as what it was taken from may be
  /// gone.
  void _useDragged(
    GraphInteractionController interaction,
    bool Function(Offset global) contains,
  ) {
    final latest = useRef(contains)..value = contains;
    final drag = interaction.value?.payload;
    useEffect(() {
      if (drag == null) return null;
      void follow() {
        final at = drag.pointer;
        if (at == null) return;
        interaction.updateDrag(drag, at, inside: latest.value(at));
      }

      drag.at.addListener(follow);
      return () => drag.at.removeListener(follow);
    }, [interaction, drag]);
  }

  void _useDragContainment(
    GraphInteractionController interaction,
    bool Function(Offset global) contains,
  ) {
    final latest = useRef(contains)..value = contains;
    useEffect(() {
      var mounted = true;
      var pending = false;
      void scheduleCheck() {
        if (!mounted || pending || interaction.value == null) return;
        pending = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          pending = false;
          if (!mounted) return;
          interaction.refreshDragContainment(latest.value);
          scheduleCheck();
        });
      }

      interaction.addListener(scheduleCheck);
      scheduleCheck();
      return () {
        mounted = false;
        interaction.removeListener(scheduleCheck);
      };
    }, [interaction]);
  }

  /// Goes back to the view a drag began with when it leaves the graph. Only the
  /// way out moved it.
  void _useWayBack(
    GraphViewportController viewport,
    ValueGetter<bool?> dragInside,
    List<Listenable> moves,
  ) {
    final latest = useRef(dragInside)..value = dragInside;
    useEffect(() {
      Matrix4? home;
      var inside = false;
      void follow() {
        final now = latest.value();
        if (now == null) {
          home = null;
          inside = false;
          return;
        }
        final began = home ??= Matrix4.copy(viewport.transformation.value);
        final left = inside && !now;
        inside = now;
        if (!left || viewport.transformation.value == began) return;
        viewport.animateTo(
          Matrix4.copy(began),
          duration: const Duration(milliseconds: 340),
          curve: Curves.easeInOutCubic,
        );
      }

      // It may have begun already when what it moves along with is known.
      follow();
      final all = Listenable.merge(moves)..addListener(follow);
      return () => all.removeListener(follow);
    }, [viewport, ...moves]);
  }

  /// Moves the view while a person holds an element at its edge, faster the
  /// nearer it is and never before it stayed there a moment.
  void _usePanAtEdge(
    GraphViewportController viewport,
    RenderBox? Function(GlobalKey key) boxOf,
    GlobalKey viewerKey,
    ValueGetter<Offset?> pointer,
    VoidCallback onMoved,
    Listenable? moves,
  ) {
    final latest = useRef(onMoved)..value = onMoved;
    final held = useRef(pointer)..value = pointer;
    final before = useRef(Duration.zero);
    final stayed = useRef(0.0);
    final provider = useSingleTickerProvider();
    late final Ticker ticker;
    ticker = useMemoized(
      () => provider.createTicker((elapsed) {
        final passed = (elapsed - before.value).inMicroseconds / 1e6;
        before.value = elapsed;
        final viewer = boxOf(viewerKey);
        final at = held.value();
        // A drag can end without a build.
        if (at == null) return ticker.stop();
        if (viewer == null) return;
        final local = viewer.globalToLocal(at);
        double push(double at, double room) => at < _edge
            ? clampDouble(1 - at / _edge, 0, 1)
            : -clampDouble(1 - (room - at) / _edge, 0, 1);
        final by = Offset(
          push(local.dx, viewer.size.width),
          push(local.dy, viewer.size.height),
        );
        if (by == Offset.zero) stayed.value = 0;
        if (by == Offset.zero || passed <= 0) {
          // The hand stays where it is while the view is on its way.
          if (viewport.moving) latest.value();
          return;
        }
        stayed.value += min(passed, 0.05);
        final ease = clampDouble((stayed.value - _edgeStay) / 0.25, 0, 1);
        if (ease == 0) return;
        viewport.pan(by * 620 * ease * min(passed, 0.05));
        latest.value();
      }),
      [provider],
    );
    useEffect(() => ticker.dispose, [ticker]);
    void follow() {
      final near = held.value() != null;
      if (near && !ticker.isActive) {
        before.value = Duration.zero;
        stayed.value = 0;
        unawaited(ticker.start());
      } else if (!near && ticker.isActive) {
        ticker.stop();
      }
    }

    useEffect(() {
      follow();
      return null;
    });
    useEffect(() {
      moves?.addListener(follow);
      return () => moves?.removeListener(follow);
    }, [moves]);
  }

  /// What the film shows and how much of the film. While the trail is empty the
  /// graph looks as it always does. What was on the film stays there until all
  /// of the film is gone.
  ({GraphTrail? trail, double film}) _useFilm(
    BuildContext context,
    GraphTrail? trail,
  ) {
    final still = MediaQuery.disableAnimationsOf(context);
    final lit = trail != null && !trail.isEmpty;
    final clock = useAnimationController(
      duration: const Duration(milliseconds: 1000),
      reverseDuration: const Duration(milliseconds: 360),
      initialValue: lit ? 1 : 0,
    );
    final last = useRef(trail);
    if (trail != null && (lit || (last.value?.isEmpty ?? true))) {
      last.value = trail;
    }
    // Something that happens on a graph in its own colors flashes at once, so
    // the film is there sooner than when a person turns it on.
    final wasOn = usePrevious(trail != null) ?? false;
    useEffect(() {
      if (still) {
        clock.value = lit ? 1 : 0;
      } else if (lit) {
        unawaited(
          clock.animateTo(
            1,
            duration: wasOn ? const Duration(milliseconds: 240) : null,
          ),
        );
      } else {
        unawaited(clock.reverse());
      }
      return null;
    }, [lit, still]);
    return (
      trail: _useMoving(last.value, still: still),
      film: Curves.easeInOutCubic.transform(useAnimation(clock)),
    );
  }

  /// Lets what the trail lights come and go softly. How light goes along it is
  /// up to the [GraphTrailMotion].
  GraphTrail? _useMoving(GraphTrail? trail, {required bool still}) {
    final clock = useAnimationController(
      duration: const Duration(milliseconds: 200),
      initialValue: 1,
    );
    final turned = Curves.easeOut.transform(useAnimation(clock));
    final from = useRef(trail);
    final now = useRef(trail);
    if (now.value != trail) {
      from.value = switch ((from.value, now.value)) {
        (final from?, final now?) => GraphTrail.between(from, now, turned),
        _ => trail,
      };
      now.value = trail;
      if (from.value != trail && !still) clock.value = 0;
    }
    useEffect(() {
      if (clock.value < 1) unawaited(clock.forward());
      return null;
    }, [trail]);
    return switch ((from.value, trail)) {
      (final from?, final trail?) when clock.value < 1 => GraphTrail.between(
        from,
        trail,
        clock.value == 0 ? 0 : turned,
      ),
      _ => trail,
    };
  }

  GraphLightTurn _useLight(BuildContext context, GraphLight light) {
    final still = MediaQuery.disableAnimationsOf(context);
    final clock = useAnimationController(
      duration: const Duration(milliseconds: 160),
      initialValue: 1,
    );
    final now = useRef(light);
    // Light that goes out waits a moment. After a drop it takes a few frames
    // until the pointer is on a card again, and nothing may blink in between.
    final goesOut = now.value.elements.isEmpty && now.value.edge == null;
    final passed = useAnimation(clock);
    final turned = goesOut ? const Interval(0.45, 1).transform(passed) : passed;
    final before = useRef(light);
    final starts = useRef(false);
    if (now.value != light) {
      // What hardly shows yet is not what the next light comes from.
      if (turned > 0.5) before.value = now.value;
      now.value = light;
      clock.duration = Duration(
        milliseconds: light.elements.isEmpty && light.edge == null ? 290 : 160,
      );
      if (!still && !starts.value) {
        starts.value = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          starts.value = false;
          if (context.mounted) unawaited(clock.forward(from: 0));
        });
      }
    }
    return GraphLightTurn(
      before: before.value,
      now: light,
      turned: still ? 1 : (starts.value ? 0 : turned),
    );
  }

  /// Goes from cards to sketches and back in a moment of its own, so a graph
  /// never comes to rest halfway.
  double _useDetail(BuildContext context, GraphViewportController viewport) {
    final still = MediaQuery.disableAnimationsOf(context);
    final clock = useAnimationController(
      duration: still ? Duration.zero : const Duration(milliseconds: 240),
      initialValue: viewport.scale < RenderGraphSurface.readable ? 0 : 1,
    );
    useEffect(() {
      var near = viewport.scale >= RenderGraphSurface.readable;
      void check() {
        final now = viewport.scale >= RenderGraphSurface.readable;
        if (now == near) return;
        near = now;
        unawaited(near ? clock.forward() : clock.reverse());
      }

      viewport.transformation.addListener(check);
      return () => viewport.transformation.removeListener(check);
    }, [viewport, clock]);
    return useAnimation(clock);
  }

  _Built _useBuilt() {
    final revision = useState(0);
    final context = useContext();
    return useMemoized(
      () => _Built(() {
        if (context.mounted) revision.value++;
      }),
    );
  }
}

/// The elements of a graph that are built, and their widgets.
///
/// A widget stays the same one while its element does, so moving the view or
/// one element builds none of the others again.
/// What a person let go over the graph that it does not have yet.
@immutable
class _LetGo {
  const _LetGo({
    this.at = Duration.zero,
    this.cards = const {},
    this.aside = _none,
  });

  static Offset _none() => Offset.zero;

  final Duration at;

  /// Where the hand had them.
  final Map<GraphIdentifier, Rect> cards;

  /// How far they showed from there.
  final ValueGetter<Offset> aside;

  /// The [cards], unless that is too long ago for one that comes now.
  Map<GraphIdentifier, Rect> get now =>
      SchedulerBinding.instance.currentSystemFrameTimeStamp - at >
          const Duration(seconds: 2)
      ? const {}
      : cards.map((id, card) => MapEntry(id, card.shift(aside())));
}

class _Built {
  _Built(this._again);

  final VoidCallback _again;
  final _widgets =
      <
        GraphIdentifier,
        ({GraphPlacedElement placed, List<Object> by, Widget widget})
      >{};
  bool _waits = false;

  List<GraphPlacedElement> visible(
    GraphLayoutResult layout,
    Rect viewport, {
    required Set<String> retained,
  }) {
    final wanted = layout.visibleElements(
      viewport,
      overscan: Graph.kGraphViewportOverscan,
      retainedIds: retained,
    );
    // What is built stays a while when it leaves, for a person who comes back.
    final near = viewport.inflate(Graph.kGraphViewportOverscan * 3);
    bool has(GraphPlacedElement it) => _widgets.containsKey(it.id);
    final missing = [
      for (final placed in wanted)
        if (placed.element.sketch != null &&
            !has(placed) &&
            !retained.contains(placed.id.id))
          placed,
    ];
    final late = missing.length <= _builtAtOnce
        ? const <GraphIdentifier>{}
        : {
            for (final placed
                in missing
                    .sortedBy<num>(
                      (it) =>
                          (it.bounds.center - viewport.center).distanceSquared,
                    )
                    .skip(_builtAtOnce))
              placed.id,
          };
    if (late.isNotEmpty && !_waits) {
      _waits = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _waits = false;
        _again();
      });
    }
    final wantedIds = {for (final placed in wanted) placed.id};
    final shown = [
      for (final placed in layout.paintOrder)
        if (wantedIds.contains(placed.id)
            ? !late.contains(placed.id)
            : has(placed) &&
                  placed.element.sketch != null &&
                  placed.isVisibleIn(near))
          placed,
    ];
    final ids = {for (final placed in shown) placed.id};
    _widgets.removeWhere((id, _) => !ids.contains(id));
    return shown;
  }

  Widget widget(
    GraphPlacedElement placed,
    List<Object> by,
    Widget Function() build,
  ) {
    final known = _widgets[placed.id];
    if (known != null &&
        identical(known.placed.element, placed.element) &&
        known.placed.presence == placed.presence &&
        listEquals(known.by, by)) {
      return known.widget;
    }
    final widget = build();
    _widgets[placed.id] = (placed: placed, by: by, widget: widget);
    return widget;
  }
}

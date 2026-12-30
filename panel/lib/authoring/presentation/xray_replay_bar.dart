import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// A page with the [XRayReplayBar] over the bottom of it while a person looks
/// back at a run. The page keeps its place below it, see [PageCover], and the
/// bar stays where it is while the page changes.
class XRayReplayDock extends HookConsumerWidget {
  const XRayReplayDock({required this.scope, required this.child, super.key});

  final AuthoringScope scope;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final replay = ref.watch(xRayReplayingProvider(scope));
    final last = useRef(replay);
    if (replay != null) last.value = replay;
    final comes = useAnimationController(
      duration: const Duration(milliseconds: 280),
      reverseDuration: const Duration(milliseconds: 200),
      initialValue: replay == null ? 0 : 1,
    );
    final still = MediaQuery.disableAnimationsOf(context);
    useEffect(() {
      if (still) {
        comes.value = replay == null ? 0 : 1;
      } else {
        unawaited(replay == null ? comes.reverse() : comes.forward());
      }
      return null;
    }, [replay == null, still]);
    final eased = useMemoized(
      () => CurveTween(curve: Curves.easeOutCubic).animate(comes),
      [comes],
    );
    final gone = useListenableSelector(comes, () => comes.value == 0);
    final height = useState(0.0);
    return Stack(
      children: [
        Positioned.fill(
          child: PageCover(
            height: replay == null && gone ? 0 : height.value,
            comes: eased,
            child: child,
          ),
        ),
        if (last.value case final shown? when !gone || replay != null)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: ClipRect(
              child: AnimatedBuilder(
                animation: eased,
                builder: (context, bar) => Align(
                  alignment: Alignment.topCenter,
                  heightFactor: eased.value,
                  child: bar,
                ),
                child: _TellsHeight(
                  onHeight: (told) {
                    if (context.mounted) height.value = told;
                  },
                  child: ExcludeFocus(
                    excluding: replay == null,
                    child: XRayReplayBar(
                      key: ObjectKey(shown.position),
                      scope: scope,
                      replay: shown,
                      onClose: ref
                          .read(xRayReplayingProvider(scope).notifier)
                          .close,
                      onAgain: () => ref
                          .read(xRayReplayingProvider(scope).notifier)
                          .openNewest(still: still),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Tells how high its child is once that is laid out, and again when it changes.
class _TellsHeight extends SingleChildRenderObjectWidget {
  const _TellsHeight({required this.onHeight, required super.child});

  final ValueChanged<double> onHeight;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderTellsHeight(onHeight);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderTellsHeight).onHeight = onHeight;
}

class _RenderTellsHeight extends RenderProxyBox {
  _RenderTellsHeight(this.onHeight);

  ValueChanged<double> onHeight;
  double? _told;

  @override
  void performLayout() {
    super.performLayout();
    if (_told == size.height) return;
    final told = _told = size.height;
    // Nothing can be built again while this is laid out.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (attached && _told == told) onHeight(told);
    });
  }
}

/// Goes through what happened, on the time of a run: what a person drags,
/// scrolls or steps through is the moment that the page shows.
///
/// It has the parts and the colors of the timeline of a scene.
class XRayReplayBar extends HookConsumerWidget {
  const XRayReplayBar({
    required this.scope,
    required this.replay,
    required this.onClose,
    required this.onAgain,
    super.key,
  });

  final AuthoringScope scope;
  final XRayReplay replay;
  final VoidCallback onClose;

  /// Goes to the run that came after this one.
  final VoidCallback onAgain;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final position = replay.position;
    final focus = useFocusNode(debugLabel: "Replay");
    useEffect(() {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) focus.requestFocus();
      });
      return null;
    }, [focus]);
    void turn() => position.plays ? position.pause() : position.play();
    return Material(
      color: context.theme.colorScheme.surfaceContainer,
      child: AnswersAnywhere(
        shortcuts: [
          ActionShortcut.direction(
            command: ReplayCommands.step,
            priority: 30,
            onDirection: (_, direction) => position.stepBy(switch (direction) {
              TraversalDirection.left || TraversalDirection.up => -1,
              TraversalDirection.right || TraversalDirection.down => 1,
            }),
          ),
          ActionShortcut(
            command: ReplayCommands.play,
            priority: 29,
            onInvoke: (_) => turn(),
          ),
          if (replay.again)
            ActionShortcut(
              command: ReplayCommands.again,
              priority: 27,
              onInvoke: (_) => onAgain(),
            ),
          ActionShortcut(
            command: NavigationCommands.dismiss,
            label: "Close the replay",
            priority: 28,
            onInvoke: (_) => onClose(),
          ),
        ],
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Controls(
              scope: scope,
              replay: replay,
              onTurn: turn,
              onClose: onClose,
              onAgain: replay.again ? onAgain : null,
            ),
            _Strip(scope: scope, replay: replay, focus: focus),
          ],
        ),
      ),
    );
  }
}

/// What is called [entry], also when it is gone.
String _nameOf(WidgetRef ref, AuthoringScope scope, skir.ResourceId? entry) =>
    (entry == null
        ? null
        : ref.watch(resourceAppearanceProvider(scope, entry))?.name) ??
    "Something that is gone";

/// The buttons, and what the moment is about. The words change in their place,
/// so a person can read them while the run goes by. They have a row of their own
/// where the buttons would leave no room for them.
class _Controls extends HookConsumerWidget {
  const _Controls({
    required this.scope,
    required this.replay,
    required this.onTurn,
    required this.onClose,
    required this.onAgain,
  });

  final AuthoringScope scope;
  final XRayReplay replay;
  final VoidCallback onTurn;
  final VoidCallback onClose;

  /// Goes to a newer run, while there is one.
  final VoidCallback? onAgain;

  /// The room of a button with only an icon, which grows along with the text.
  static double _buttonFor(TextScaler scaler) => 36 + scaler.scale(8);

  /// The room that the words need beside the buttons, at the usual size of text.
  static const _roomForWords = 120.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final position = replay.position;
    final plays = useListenableSelector(position, () => position.plays);
    final at = replay.reached;
    final cut = replay.path.path.cut;
    final quiet = _quietOf(context);
    Widget button(String label, IconData icon, VoidCallback? act, Command by) =>
        Button.icon(
          label: label,
          tooltip: label,
          icon: Icon(icon),
          command: by,
          onPressed: act,
        );
    final steps = [
      button(
        plays ? "Pause" : "Play",
        plays ? Icons.pause_rounded : Icons.play_arrow_rounded,
        onTurn,
        ReplayCommands.play,
      ),
      button(
        "Event before",
        Icons.skip_previous_rounded,
        at == 0 ? null : () => position.stepBy(-1),
        ReplayCommands.step,
      ),
      button(
        "Next event",
        Icons.skip_next_rounded,
        at == replay.steps.length - 1 ? null : () => position.stepBy(1),
        ReplayCommands.step,
      ),
    ];
    final close = button(
      "Close the replay",
      Icons.close_rounded,
      onClose,
      NavigationCommands.dismiss,
    );
    final words = _Moment(scope: scope, replay: replay);
    final count = Text("${at + 1} of ${replay.steps.length}", style: quiet);
    final between = SizedBox(width: context.spacing.space2);
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: context.spacing.space2,
        vertical: 6,
      ),
      child: LayoutBuilder(
        builder: (context, room) {
          final scaler = MediaQuery.textScalerOf(context);
          final button = _buttonFor(scaler);
          final buttons =
              (steps.length + 1 + (cut ? 1 : 0)) * button +
              context.spacing.space2 * 2;
          // The longest it gets, so nothing moves along with it.
          final counts = scaler.scale(
            "${replay.steps.length} of ${replay.steps.length}".length * 7,
          );
          final left = room.maxWidth - buttons - counts;
          // There is always room for a newer run, or the words would move when
          // one comes.
          final beside = left - button >= scaler.scale(_roomForWords);
          final offer = _Again(
            words:
                (beside
                    ? left - scaler.scale(_roomForWords)
                    : room.maxWidth - buttons) >=
                _Again.roomFor(context),
            onPressed: onAgain,
          );
          if (beside) {
            return Row(
              children: [
                ...steps,
                between,
                Expanded(child: words),
                between,
                offer,
                if (cut) const _BeginningGone(),
                count,
                close,
              ],
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: context.spacing.space2,
                ),
                child: Row(
                  children: [
                    Expanded(child: words),
                    between,
                    count,
                  ],
                ),
              ),
              Row(
                children: [
                  ...steps,
                  const Spacer(),
                  offer,
                  if (cut) const _BeginningGone(),
                  close,
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

TextStyle _quietOf(BuildContext context) =>
    context.theme.textTheme.bodySmall!.copyWith(
      fontSize: 12,
      height: 1.3,
      color: context.colors.contentSecondary,
      fontFeatures: const [.tabularFigures()],
    );

/// What happened at the moment, on which page and how long after what came
/// before it.
class _Moment extends ConsumerWidget {
  const _Moment({required this.scope, required this.replay});

  final AuthoringScope scope;
  final XRayReplay replay;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final at = replay.reached;
    final now = replay.now;
    final quiet = _quietOf(context);
    final later = switch (at) {
      0 when replay.path.path.cut => "the first that is left",
      0 => "where it began",
      _ => switch (now.moment.at.difference(replay.steps[at - 1].moment.at)) {
        final wait when wait.inMilliseconds < 50 => "right away",
        final wait => "${wait.lasted} later",
      },
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          spacing: 6,
          children: [
            if (now.moment.failed)
              XRaySign(XRayMeaning.failed, color: context.colors.danger),
            Flexible(
              child: Text(
                _nameOf(ref, scope, now.moment.entry),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.theme.textTheme.bodyMedium!.strong.copyWith(
                  color: context.colors.contentPrimary,
                  height: 1.25,
                ),
              ),
            ),
          ],
        ),
        LayoutBuilder(
          builder: (context, room) => Row(
            children: [
              // The page also stands on its row and above the page itself, so
              // it gives way before the time does.
              Flexible(
                child: Text(
                  _nameOf(ref, scope, now.page),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: quiet,
                ),
              ),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: room.maxWidth),
                child: Text(
                  ", ${now.moment.failed ? "went wrong " : ""}$later",
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: quiet,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Says for as long as the replay is open that the run began before its first
/// event, and why that is all there is.
class _BeginningGone extends StatelessWidget {
  const _BeginningGone();

  @override
  Widget build(BuildContext context) => Tooltip(
    message:
        "Only the last ${skir.evidenceKept.records} events of a player are "
        "kept, so the beginning of this run is gone.",
    trigger: TooltipTriggerMode.tap,
    child: Semantics(
      label: "The beginning is gone",
      child: SizedBox.square(
        dimension: 40,
        child: Icon(
          Icons.history_toggle_off_rounded,
          size: 20,
          color: context.colors.contentSecondary,
        ),
      ),
    ),
  );
}

/// Offers the run that came after the one in view, once there is one.
class _Again extends StatelessWidget {
  const _Again({required this.words, required this.onPressed});

  static const _offer = "Happened again";

  /// How wide it is with words, for the size of text of a person.
  static double roomFor(BuildContext context) {
    final words = TextPainter(
      text: TextSpan(text: _offer, style: context.theme.textTheme.labelLarge),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final width = words.width;
    words.dispose();
    // Around them are the icon, the padding and the space after it.
    return width + 80;
  }

  /// Whether there is room for more than a sign.
  final bool words;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final offer = onPressed == null
        ? const SizedBox.shrink()
        : words
        ? Padding(
            padding: EdgeInsets.only(right: context.spacing.space2),
            child: Button(
              label: _offer,
              tooltip: "Look at the new one",
              icon: const Icon(Icons.update_rounded),
              command: ReplayCommands.again,
              onPressed: onPressed,
            ),
          )
        : Button.icon(
            label: _offer,
            tooltip: "Happened again. Look at the new one",
            icon: const Icon(Icons.update_rounded),
            command: ReplayCommands.again,
            onPressed: onPressed,
          );
    // Without motion it is there at once, which this cannot do.
    if (MediaQuery.disableAnimationsOf(context)) return offer;
    return AnimatedSize(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      alignment: Alignment.centerRight,
      child: offer,
    );
  }
}

/// The parts of a timeline, with the events of the run on them. It has a row for
/// each page where there is room for their names, and one row that goes by below
/// a light that stands still where there is not.
class _Strip extends StatelessWidget {
  const _Strip({
    required this.scope,
    required this.replay,
    required this.focus,
  });

  final AuthoringScope scope;
  final XRayReplay replay;
  final FocusNode focus;

  /// Below this width the run is one row.
  static const _roomForRows = 560.0;

  /// How wide an event is at least, for its icon, and at most.
  static const _narrow = 28.0;
  static const _wide = 156.0;

  /// The most rows that show. The one of the moment is always among them.
  static const _rows = 3;

  static TimelineStyle _styleOf(BuildContext context) {
    final base = TimelineStyle.fallback(Theme.of(context));
    return TimelineStyle(
      rulerHeight: 26,
      lanes: const TimelineLanes(height: 28, gap: 3, padding: 5),
      headerPadding: base.headerPadding,
      minHeaderWidth: base.minHeaderWidth,
      maxHeaderWidth: base.maxHeaderWidth,
      minPixelsPerFrame: _narrow,
      maxPixelsPerFrame: _wide,
      gridMinorMinSpacing: base.gridMinorMinSpacing,
      gridMajorMinSpacing: base.gridMajorMinSpacing,
      gridTickSteps: const [1, 5, 10, 50, 100, 500, 1000],
      trailingFrames: 0,
      minSegmentWidth: 4,
      keyframeWidth: base.keyframeWidth,
      keyframeSize: base.keyframeSize,
      edgeHandleWidth: 0,
      palette: base.palette,
    );
  }

  static TimelineIdentifier _rowOf(skir.ResourceId? page) =>
      TimelineIdentifier("row ${page?.value}");

  TimelineLayoutResult _layOut({required bool film}) {
    final steps = replay.steps;
    final rows = <TimelineIdentifier, (skir.ResourceId?, List<int>)>{};
    for (final (index, step) in steps.indexed) {
      final page = film ? null : step.page;
      (rows[_rowOf(page)] ??= (page, [])).$2.add(index);
    }
    return const TimelineLayoutEngine().build(
      data: TimelineData(
        tracks: [
          for (final MapEntry(key: id, value: (page, events)) in rows.entries)
            TimelineTrack(
              id: id,
              header: (_) => _PageName(scope: scope, page: page),
              elements: [
                for (final event in events)
                  TimelineSegment(
                    id: TimelineIdentifier("$event"),
                    parentId: null,
                    startFrame: event,
                    endFrame: max(event, steps[event].over - 1),
                    children: const [],
                    // The strip builds an event with the moment it is at.
                    builder: (_, _) => const SizedBox.shrink(),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  /// What stands beside the line of an [event]: the time since the run began,
  /// where that is another than before.
  String? _timeOf(int event) {
    if (event >= replay.steps.length) return null;
    final time = replay.timeOf(event).onClock;
    return event > 0 && time == replay.timeOf(event - 1).onClock ? null : time;
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, room) => HookBuilder(
      builder: (context) =>
          _strip(context, film: room.maxWidth < _roomForRows, room: room),
    ),
  );

  Widget _strip(
    BuildContext context, {
    required bool film,
    required BoxConstraints room,
  }) {
    final position = replay.position;
    final style = useMemoized(() => _styleOf(context), [Theme.of(context)]);
    final layout = useMemoized(() => _layOut(film: film), [position, film]);
    final focused = useListenableSelector(focus, () => focus.hasPrimaryFocus);
    final byKeys =
        focused &&
        FocusManager.instance.highlightMode == FocusHighlightMode.traditional;
    final count = replay.steps.length;
    final first = replay.reached == 0;
    final last = replay.reached == count - 1;
    // Only what looks another way is built again, so a long run stays smooth.
    final built = useMemoized(() => <int, _Event>{}, [position, film]);
    _Event eventOf(TimelinePlacedElement placed, double at) {
      final (event, last) = placed.frames;
      final now = _Event(
        scope: scope,
        step: replay.steps[event],
        // How much the light is on it, and how much of it happened.
        lit: 1 - clampDouble(max(event - at, at - last), 0, 1),
        happened: clampDouble(at - event + 1, 0, 1),
        hidden: placed.shownFrom,
        onPressed: () => position.goTo(event),
      );
      final before = built[event];
      return before != null && before.looksLike(now)
          ? before
          : built[event] = now;
    }

    String said(int event) => "${event + 1} of $count";
    final headers = film ? 0.0 : 168.0;
    final all = const TimelinePlacementEngine().build(
      layout: layout,
      viewport: const TimelineViewport(
        headerWidth: 0,
        planeWidth: 0,
        planeHeight: 0,
        horizontalOffset: 0,
        verticalOffset: 0,
        pixelsPerFrame: 1,
      ),
      style: style,
    );
    final rows = all.tracks.map((row) => row.height).toList();
    final height = min(all.contentHeight, rows.take(_rows).sum);
    final width = max(1.0, room.maxWidth - headers);
    final per = film
        ? min(_wide, width / 2.6)
        : clampDouble(width / count, _narrow, _wide);
    // Where the view is while the light goes from the first to the last.
    final beyond = max(0.0, count * per - width);
    double leftAt(double at) => film
        ? (at + 0.5) * per - width / 2
        : count < 2
        ? 0
        : beyond * at / (count - 1);
    // By how many events the light goes on for one pixel of the hand. The
    // light stays under the hand, and a film goes along with it.
    final reach = film
        ? -1 / per
        : 1 / max(1, per - (count < 2 ? 0 : beyond / (count - 1)));
    return _Hand(
      position: position,
      reach: reach,
      wheel: 1 / (film ? per : max(per - beyond / max(1, count - 1), 24)),
      onTap: (at) {
        focus.requestFocus();
        final x = at.dx - headers + leftAt(position.value);
        if (at.dx >= headers) position.goTo((x / per).floor());
      },
      child: Focus(
        focusNode: focus,
        child: Semantics(
          slider: true,
          label: "Moment of the replay",
          value: said(replay.reached),
          increasedValue: last ? null : said(replay.reached + 1),
          decreasedValue: first ? null : said(replay.reached - 1),
          onIncrease: last ? null : () => position.stepBy(1),
          onDecrease: first ? null : () => position.stepBy(-1),
          child: SizedBox(
            height: style.rulerHeight + height,
            child: ListenableBuilder(
              listenable: position,
              builder: (context, _) {
                final at = position.value;
                final viewport = TimelineViewport(
                  headerWidth: headers,
                  planeWidth: width,
                  planeHeight: height,
                  horizontalOffset: leftAt(at),
                  verticalOffset: _topAt(at, all, height),
                  pixelsPerFrame: per,
                  overscanFrames: 2,
                  overscanExtent: 40,
                );
                final placement = const TimelinePlacementEngine().build(
                  layout: layout,
                  viewport: viewport,
                  style: style,
                );
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    Positioned(
                      left: headers,
                      top: 0,
                      right: 0,
                      height: style.rulerHeight,
                      child: TimelineRuler(
                        viewport: viewport,
                        style: style,
                        labelOf: _timeOf,
                      ),
                    ),
                    Positioned(
                      left: headers,
                      top: style.rulerHeight,
                      right: 0,
                      bottom: 0,
                      child: ClipRect(
                        child: TimelinePlane(
                          placement: placement,
                          viewport: viewport,
                          style: style,
                          children: [
                            for (final placed in placement.visibleElements)
                              TimelinePlaneChild(
                                key: ValueKey(placed.element.id),
                                rect: placed.rect,
                                child: eventOf(placed, at),
                              ),
                          ],
                        ),
                      ),
                    ),
                    if (headers > 0)
                      Positioned(
                        left: 0,
                        top: style.rulerHeight,
                        width: headers,
                        bottom: 0,
                        child: _Headers(
                          placement: placement,
                          viewport: viewport,
                          style: style,
                          now: _rowOf(replay.now.page),
                        ),
                      ),
                    Positioned(
                      left: headers,
                      top: 0,
                      right: 0,
                      bottom: 0,
                      child: IgnorePointer(
                        child: CustomPaint(
                          painter: _MomentPainter(
                            x: (at + 0.5) * per - leftAt(at),
                            top: style.rulerHeight,
                            light: context.colors.brand,
                            ring: byKeys ? context.colors.focusRing : null,
                            names: [
                              for (final placed in placement.visibleElements)
                                placed.rect.shift(
                                  Offset(
                                    -viewport.horizontalOffset,
                                    style.rulerHeight - viewport.verticalOffset,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  /// How far down the rows are when the light is [at] a moment, so that the row
  /// of that moment shows.
  double _topAt(double at, TimelinePlacementResult all, double height) {
    if (all.contentHeight <= height) return 0;
    double middleOf(int event) {
      final row = all.tracks.firstWhere(
        (it) => it.track.id == _rowOf(replay.steps[event].page),
        orElse: () => all.tracks.first,
      );
      return row.top + row.height / 2;
    }

    final from = at.floor();
    final middle = lerpDouble(
      middleOf(from),
      middleOf(min(from + 1, replay.steps.length - 1)),
      at - from,
    )!;
    return clampDouble(middle - height / 2, 0, all.contentHeight - height);
  }
}

/// Lets a person take the moment along: with a drag, a wheel or two fingers.
/// It goes by how far they move and not to where they press, so nothing jumps.
class _Hand extends HookWidget {
  const _Hand({
    required this.position,
    required this.reach,
    required this.wheel,
    required this.onTap,
    required this.child,
  });

  final ReplayPosition position;

  /// The events that go by for one pixel of a drag, and for one of a wheel.
  final double reach;
  final double wheel;
  final ValueChanged<Offset> onTap;
  final Widget child;

  /// How long after the last turn of a wheel it is let go.
  static const _rest = Duration(milliseconds: 130);

  @override
  Widget build(BuildContext context) {
    final resting = useRef<Timer?>(null);
    useEffect(
      () =>
          () => resting.value?.cancel(),
      const [],
    );
    void roll(Offset by) {
      final along = by.dx.abs() > by.dy.abs() ? by.dx : by.dy;
      position.dragBy(along * wheel);
      resting.value?.cancel();
      resting.value = Timer(_rest, () => position.letGo(0));
    }

    return Listener(
      onPointerSignal: (event) {
        if (event is! PointerScrollEvent) return;
        GestureBinding.instance.pointerSignalResolver.register(
          event,
          (event) => roll((event as PointerScrollEvent).scrollDelta),
        );
      },
      onPointerPanZoomUpdate: (event) => roll(-event.panDelta),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          supportedDevices: const {
            PointerDeviceKind.touch,
            PointerDeviceKind.mouse,
            PointerDeviceKind.stylus,
          },
          dragStartBehavior: DragStartBehavior.down,
          onTapUp: (tap) => onTap(tap.localPosition),
          onHorizontalDragUpdate: (drag) =>
              position.dragBy(drag.delta.dx * reach),
          onHorizontalDragEnd: (drag) =>
              position.letGo(drag.velocity.pixelsPerSecond.dx * reach),
          onHorizontalDragCancel: () => position.letGo(0),
          child: child,
        ),
      ),
    );
  }
}

/// An event on the strip. It has light behind it while the moment is there or
/// for as long as it lasted, and is pale until the run comes to it.
class _Event extends HookConsumerWidget {
  const _Event({
    required this.scope,
    required this.step,
    required this.lit,
    required this.happened,
    required this.hidden,
    required this.onPressed,
  });

  final AuthoringScope scope;
  final XRayReplayStep step;
  final double lit;
  final double happened;

  /// How much of it went out of sight at the left. Its name stays in sight.
  final double hidden;
  final VoidCallback onPressed;

  bool looksLike(_Event other) =>
      other.lit == lit && other.happened == happened && other.hidden == hidden;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final looks = ref.watch(
      resourceAppearanceProvider(scope, step.moment.entry),
    );
    final name = _nameOf(ref, scope, step.moment.entry);
    final lit = Curves.easeInOut.transform(this.lit);
    final failed = step.moment.failed;
    final colors = context.colors;
    final light = failed ? colors.danger : colors.brand;
    final ground = Color.alphaBlend(
      light.withValues(
        alpha: (failed ? 0.12 : 0) + 0.22 * happened + 0.6 * lit,
      ),
      colors.surfaceRaised,
    );
    final ink = Color.lerp(
      Color.lerp(colors.contentSecondary, colors.contentPrimary, happened),
      failed ? colors.onDanger : colors.onBrand,
      lit,
    )!;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 1.5),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: context.shapes.smallBorderRadius,
          boxShadow: [
            if (lit > 0)
              BoxShadow(
                color: light.withValues(alpha: 0.4 * lit),
                blurRadius: 10,
              ),
          ],
        ),
        child: Tooltip(
          message: name,
          excludeFromSemantics: true,
          child: ExcludeFocus(
            child: Pressable(
              label: "Go to $name",
              radius: context.shapes.small,
              fill: ground,
              color: ink,
              onPressed: onPressed,
              child: LayoutBuilder(
                builder: (context, room) {
                  final free = room.maxWidth - hidden;
                  final icon = failed
                      ? XRaySign(XRayMeaning.failed, color: ink)
                      : ResourceIcon(icon: looks?.icon, color: ink, size: 15);
                  if (free < 60) return Center(child: icon);
                  return Padding(
                    padding: EdgeInsets.only(left: 7 + hidden, right: 6),
                    child: Row(
                      spacing: 6,
                      children: [
                        icon,
                        Expanded(
                          child: Text(
                            name,
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                            style: context.theme.textTheme.bodySmall!.strong
                                .copyWith(
                                  fontSize: 12,
                                  height: 1.2,
                                  color: ink,
                                ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The pages of the run, each beside its row.
class _Headers extends StatelessWidget {
  const _Headers({
    required this.placement,
    required this.viewport,
    required this.style,
    required this.now,
  });

  final TimelinePlacementResult placement;
  final TimelineViewport viewport;
  final TimelineStyle style;

  /// The row of the page that shows.
  final TimelineIdentifier now;

  @override
  Widget build(BuildContext context) => ClipRect(
    child: ColoredBox(
      color: style.palette.headerBackground,
      child: Stack(
        children: [
          for (final row in placement.tracks)
            Positioned(
              key: ValueKey(row.track.id),
              left: style.headerPadding,
              right: style.headerPadding / 2,
              top: row.top - viewport.verticalOffset,
              height: row.height,
              child: AnimatedOpacity(
                opacity: row.track.id == now ? 1 : 0.6,
                duration: const Duration(milliseconds: 160),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: row.track.header(context),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

class _PageName extends ConsumerWidget {
  const _PageName({required this.scope, required this.page});

  final AuthoringScope scope;
  final skir.ResourceId? page;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Text(
    _nameOf(ref, scope, page),
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: context.theme.textTheme.bodySmall!.strong.copyWith(
      fontSize: 12,
      color: context.colors.contentPrimary,
    ),
  );
}

/// The moment: a line of light through the rows, with a knob on the ruler. It
/// goes behind the events, so it never stands on a name that a person reads.
class _MomentPainter extends CustomPainter {
  const _MomentPainter({
    required this.x,
    required this.top,
    required this.light,
    required this.ring,
    required this.names,
  });

  final double x;
  final double top;
  final Color light;

  /// Around the knob while the keys of the bar work.
  final Color? ring;
  final List<Rect> names;

  @override
  void paint(Canvas canvas, Size size) {
    final knob = Offset(x, top - 7);
    final free = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size);
    for (final name in names) {
      if (name.left <= x && name.right >= x) free.addRect(name);
    }
    canvas
      ..save()
      ..clipPath(free)
      ..drawLine(
        knob,
        Offset(x, size.height),
        Paint()
          ..color = light
          ..strokeWidth = 2,
      )
      ..restore()
      ..drawCircle(knob, 5.5, Paint()..color = light);
    if (ring case final ring?) {
      canvas.drawCircle(
        knob,
        9,
        Paint()
          ..color = ring
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }
  }

  @override
  bool shouldRepaint(_MomentPainter old) =>
      old.x != x ||
      old.top != top ||
      old.light != light ||
      old.ring != ring ||
      !listEquals(old.names, names);
}

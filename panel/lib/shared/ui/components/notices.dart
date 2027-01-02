import "package:typewriter_panel/typewriter_panel.dart";

part "notices.g.dart";

/// Something that happened, told to a person.
final class Notice {
  Notice._(this.message, {required this.problem, this.undo, this._place});

  final String message;

  /// Whether something went wrong.
  final bool problem;

  /// Takes back what happened.
  final VoidCallback? undo;
  final BuildContext? _place;

  /// How long it has been told already. A person reading it stops the time.
  Duration _told = Duration.zero;

  /// Time to notice it, to read each letter, and to think about undoing it.
  Duration get stays => Duration(
    milliseconds:
        (undo != null
            ? 5000
            : problem
            ? 3500
            : 1400) +
        45 * message.length,
  );

  /// The share of its time that is left.
  double get left =>
      clampDouble(1 - _told.inMilliseconds / stays.inMilliseconds, 0, 1);

  /// A larger thing than this is a page, and a card at a page points nowhere.
  static const _largest = Size(720, 260);

  /// Where the thing it is about lies in [board], or null without one on
  /// screen.
  Rect? _placeIn(RenderBox board) {
    final place = _place;
    if (place == null || !place.mounted) return null;
    final thing = place.findRenderObject();
    if (thing is! RenderBox || !thing.attached || !thing.hasSize) return null;
    if (thing.size.isEmpty ||
        thing.size.width > _largest.width ||
        thing.size.height > _largest.height) {
      return null;
    }
    final at = MatrixUtils.transformRect(
      thing.getTransformTo(board),
      Offset.zero & thing.size,
    );
    return (Offset.zero & board.size).contains(at.center) ? at : null;
  }
}

/// Tells what happened at the thing it happened to.
///
/// A [Button] tells by itself how its action went, see [Button.doneLabel] and
/// [ToldFailure], and a field tells its own problems. This is for the rest: a
/// key, an entry of a menu that closed, or an answer that came late.
///
/// The card points at the thing. As soon as a person goes on with something
/// else it is out of their way: what was only good to know leaves, and what can
/// still be undone waits in the corner. A thing that is no longer on screen
/// sends its notice to the corner at once.
final class Teller {
  const Teller._(this._notices, this._place);

  /// Tells things about what [place] shows. It may outlive that place, for an
  /// answer that comes after it is gone.
  factory Teller.of(BuildContext place) => Teller._(
    ProviderScope.containerOf(
      place,
      listen: false,
    ).read(noticesProvider.notifier),
    place,
  );

  final Notices _notices;
  final BuildContext _place;

  /// Tells that something was done. With [undo] it offers to take that back,
  /// which replaces the offer before: only the last thing done can be undone.
  void done(String message, {VoidCallback? undo}) => _notices._tell(
    Notice._(message, problem: false, undo: undo, place: _place),
  );

  /// Tells that something went wrong.
  void problem(String message) =>
      _notices._tell(Notice._(message, problem: true, place: _place));
}

/// What the panel tells right now, oldest first.
@Riverpod(keepAlive: true)
class Notices extends _$Notices {
  /// More at once would cover the page, and nobody reads them all.
  static const _most = 3;

  @override
  List<Notice> build() => const [];

  void dismiss(Notice notice) {
    if (!ref.mounted || !state.contains(notice)) return;
    state = [
      for (final other in state)
        if (other != notice) other,
    ];
  }

  void _tell(Notice notice) {
    if (!ref.mounted) return;
    final kept = [
      for (final other in state)
        // Telling the same twice would only push the rest away.
        if (other.message != notice.message &&
            (notice.undo == null || other.undo == null))
          other,
    ];
    state = [...kept.skip(max(0, kept.length + 1 - _most)), notice];
  }
}

/// Keeps the notices in the corner of a [NoticeBoard] below [child], such as an
/// app bar whose buttons stay in reach.
class NoticesBelow extends HookWidget {
  const NoticesBelow({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final bars = context.dependOnInheritedWidgetOfExactType<_Bars>()?.bars;
    useEffect(() {
      bars?.add(context);
      return () => bars?.remove(context);
    }, [bars]);
    return child;
  }
}

class _Bars extends InheritedWidget {
  const _Bars({required this.bars, required super.child});

  final Set<BuildContext> bars;

  /// Where the lowest bar ends in [board], or null without one.
  static double? endIn(RenderBox board, Set<BuildContext> bars) => bars
      .map((bar) => bar.findRenderObject())
      .whereType<RenderBox>()
      .where((bar) => bar.hasSize)
      .map(
        (bar) => bar
            .localToGlobal(bar.size.bottomLeft(Offset.zero), ancestor: board)
            .dy,
      )
      .maxOrNull;

  @override
  bool updateShouldNotify(_Bars oldWidget) => oldWidget.bars != bars;
}

/// Shows the [Notices] over [child].
class NoticeBoard extends HookConsumerWidget {
  const NoticeBoard({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notices = ref.watch(noticesProvider);
    final board = useMemoized(GlobalKey.new);
    final bars = useMemoized(() => <BuildContext>{});
    final barsEnd = useState<double?>(null);
    // A page without an app bar can still have the title bar of the window.
    final windowBar = ref.watch(
      windowBarProvider.select((it) => it == null ? null : WindowBar.height),
    );
    final pinned = useState<({Notice notice, Rect at})?>(null);
    // The notices that have a place, at their thing or in the corner.
    final placed = useState(<Notice>[]);
    final teller = ref.read(noticesProvider.notifier);

    void goOn() {
      final here = pinned.value?.notice;
      if (here == null) return;
      pinned.value = null;
      if (here.undo == null) teller.dismiss(here);
    }

    void undo(Notice notice) {
      teller.dismiss(notice);
      notice.undo!();
    }

    // Finds the place of a new notice once this frame has laid it out.
    useEffect(() {
      final fresh = notices.lastOrNull;
      final isNew = fresh != null && !placed.value.contains(fresh);
      final here = pinned.value;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted) return;
        if (here != null && !notices.contains(here.notice)) pinned.value = null;
        if (!isNew) return;
        placed.value = notices;
        final box = board.currentContext?.findRenderObject();
        final at = box is RenderBox ? fresh._placeIn(box) : null;
        barsEnd.value = box is RenderBox ? _Bars.endIn(box, bars) : null;
        goOn();
        if (at != null) pinned.value = (notice: fresh, at: at);
      });
      return null;
    }, [notices]);

    // The card follows its thing, and lets go once that is gone.
    useEffect(() {
      final here = pinned.value;
      if (here == null) return null;
      var following = true;
      void follow(Duration _) {
        if (!following || !context.mounted) return;
        final box = board.currentContext?.findRenderObject();
        final at = box is RenderBox ? here.notice._placeIn(box) : null;
        if (at == null) return goOn();
        if (at != here.at) {
          pinned.value = (notice: here.notice, at: at);
          return;
        }
        WidgetsBinding.instance.addPostFrameCallback(follow);
      }

      WidgetsBinding.instance.addPostFrameCallback(follow);
      return () => following = false;
    }, [pinned.value]);

    final here = pinned.value?.notice;
    useEffect(() {
      if (here == null) return null;
      KeyEventResult keyed(KeyEvent event) {
        if (event is! KeyDownEvent || event.isModifier) {
          return KeyEventResult.ignored;
        }
        // Nothing happened since, so undoing means exactly this.
        if (here.undo != null &&
            GeneralCommands.undo.readIn(context, event) != null) {
          undo(here);
          return KeyEventResult.handled;
        }
        goOn();
        return KeyEventResult.ignored;
      }

      FocusManager.instance.addEarlyKeyEventHandler(keyed);
      return () => FocusManager.instance.removeEarlyKeyEventHandler(keyed);
    }, [here]);

    final cornered = [
      for (final notice in notices)
        if (notice != here && placed.value.contains(notice)) notice,
    ];
    return Stack(
      key: board,
      fit: StackFit.passthrough,
      children: [
        Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: here == null ? null : (_) => goOn(),
          child: _Bars(bars: bars, child: child),
        ),
        Positioned.fill(
          child: _Corner(
            notices: cornered,
            below: barsEnd.value ?? windowBar,
            onDismiss: teller.dismiss,
            onUndo: undo,
          ),
        ),
        Positioned.fill(
          child: _Pinned(
            pinned: pinned.value,
            onDismiss: teller.dismiss,
            onUndo: undo,
          ),
        ),
      ],
    );
  }
}

/// The notice at the thing it is about.
class _Pinned extends HookWidget {
  const _Pinned({
    required this.pinned,
    required this.onDismiss,
    required this.onUndo,
  });

  final ({Notice notice, Rect at})? pinned;
  final ValueChanged<Notice> onDismiss;
  final ValueChanged<Notice> onUndo;

  @override
  Widget build(BuildContext context) {
    final arrival = usePointingCardArrival();
    // The card keeps its words and its place while it leaves.
    final last = useRef(pinned);
    if (pinned != null) last.value = pinned;
    final gone = useState(0);
    useEffect(() {
      if (pinned != null) {
        // Of the cards at a control there is one at a time.
        cardOnScreen.value = pinned!.notice;
        arrival.forward(from: 0);
      } else {
        unawaited(
          arrival.reverse().whenComplete(() {
            if (context.mounted && arrival.isDismissed) {
              last.value = null;
              gone.value++;
            }
          }),
        );
      }
      return null;
    }, [pinned?.notice]);
    final shown = last.value;
    if (shown == null) return const SizedBox.shrink();
    final notice = shown.notice;
    return IgnorePointer(
      // What was only good to know never lies in the way of a click.
      ignoring: pinned == null || notice.undo == null && !notice.problem,
      child: PointingCardLayer(
        target: shown.at,
        arrival: arrival,
        child: _NoticeWords(
          key: ObjectKey(notice),
          notice: notice,
          onOver: () => onDismiss(notice),
          onUndo: () => onUndo(notice),
        ),
      ),
    );
  }
}

/// The notices whose thing is not on screen, or no longer where a person looks.
///
/// Top right in a large window, clear of the page and its actions. On a phone
/// at the bottom, where the thumb is.
class _Corner extends HookWidget {
  const _Corner({
    required this.notices,
    required this.below,
    required this.onDismiss,
    required this.onUndo,
  });

  final List<Notice> notices;

  /// Where the app bar ends, or null without one.
  final double? below;
  final ValueChanged<Notice> onDismiss;
  final ValueChanged<Notice> onUndo;

  @override
  Widget build(BuildContext context) {
    // One that left the list still has to leave the screen.
    final onScreen = useRef(<Notice>[]);
    final gone = useState(0);
    onScreen.value = [
      ...onScreen.value,
      for (final notice in notices)
        if (!onScreen.value.contains(notice)) notice,
    ];
    final phone = context.isMobile;
    final cards = [
      for (final notice in onScreen.value)
        _CornerCard(
          key: ObjectKey(notice),
          notice: notice,
          leaving: !notices.contains(notice),
          fromTop: !phone,
          onDismiss: () => onDismiss(notice),
          onUndo: () => onUndo(notice),
          onGone: () {
            onScreen.value = [...onScreen.value]..remove(notice);
            gone.value++;
          },
        ),
    ];
    return SafeArea(
      minimum: EdgeInsets.fromLTRB(
        context.spacing.space4,
        switch (below) {
          final below? when !phone => below + context.spacing.space2,
          _ => context.spacing.space4,
        },
        context.spacing.space4,
        context.spacing.space4,
      ),
      child: Align(
        alignment: phone ? Alignment.bottomCenter : Alignment.topRight,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: phone
              ? CrossAxisAlignment.center
              : CrossAxisAlignment.end,
          // The newest is always nearest to the edge it came from.
          children: phone ? cards : cards.reversed.toList(),
        ),
      ),
    );
  }
}

/// One notice in the corner. It slides in from the edge, and a swipe back to
/// that edge sends it away.
class _CornerCard extends HookWidget {
  const _CornerCard({
    required this.notice,
    required this.leaving,
    required this.fromTop,
    required this.onDismiss,
    required this.onUndo,
    required this.onGone,
    super.key,
  });

  final Notice notice;
  final bool leaving;
  final bool fromTop;
  final VoidCallback onDismiss;
  final VoidCallback onUndo;
  final VoidCallback onGone;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final arrival = useAnimationController(
      duration: const Duration(milliseconds: 380),
      reverseDuration: const Duration(milliseconds: 180),
    );
    final pulled = useState<double>(0);
    useEffect(() {
      if (leaving) {
        unawaited(
          arrival.reverse().whenComplete(() {
            if (context.mounted) onGone();
          }),
        );
      } else {
        arrival.forward();
      }
      return null;
    }, [leaving]);

    final colors = context.colors;
    final away = fromTop ? -1.0 : 1.0;
    final card = DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceEmphasized,
        borderRadius: context.shapes.largeBorderRadius,
        boxShadow: [
          BoxShadow(
            color: colors.shadow.withValues(
              alpha: context.isDarkMode ? 0.24 : 0.1,
            ),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: _NoticeWords(
        notice: notice,
        done: leaving,
        onOver: onDismiss,
        onUndo: onUndo,
        onDismiss: onDismiss,
      ),
    );
    return AnimatedBuilder(
      animation: arrival,
      builder: (context, child) {
        final along = arrival.value;
        final risen = leaving || still
            ? Curves.easeOutCubic.transform(along)
            : Curves.easeOutBack.transform(along);
        return Opacity(
          opacity: Curves.easeOut.transform(along),
          child: Align(
            alignment: fromTop ? Alignment.bottomRight : Alignment.topCenter,
            widthFactor: 1,
            heightFactor: Curves.easeOutCubic.transform(along),
            child: Transform.translate(
              offset: Offset(
                0,
                still ? 0 : (1 - risen) * 28 * away + pulled.value * away,
              ),
              child: child,
            ),
          ),
        );
      },
      child: GestureDetector(
        onVerticalDragUpdate: (drag) =>
            pulled.value = max(0, pulled.value + drag.delta.dy * away),
        onVerticalDragEnd: (drag) {
          if (pulled.value > 24 || (drag.primaryVelocity ?? 0) * away > 300) {
            onDismiss();
          } else {
            pulled.value = 0;
          }
        },
        child: Padding(
          padding: EdgeInsets.only(
            top: fromTop ? 0 : context.spacing.space2,
            bottom: fromTop ? context.spacing.space2 : 0,
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: card,
          ),
        ),
      ),
    );
  }
}

/// What a notice says and offers. Its mark tells how it went, and the ring
/// around that how long the notice stays. Pointing at it stops the time.
class _NoticeWords extends HookWidget {
  const _NoticeWords({
    required this.notice,
    required this.onOver,
    required this.onUndo,
    this.onDismiss,
    this.done = false,
    super.key,
  });

  final Notice notice;

  /// Its time is up.
  final VoidCallback onOver;
  final VoidCallback onUndo;

  /// Sends it away, for a notice that a click elsewhere does not.
  final VoidCallback? onDismiss;
  final bool done;

  static const _tick = Duration(milliseconds: 50);

  @override
  Widget build(BuildContext context) {
    final reading = useState(false);
    // A person who needs longer decides when it goes.
    final stays =
        onDismiss != null && MediaQuery.accessibleNavigationOf(context);
    final left = useState(notice.left);
    useEffect(() {
      if (done || reading.value || stays) return null;
      final clock = Timer.periodic(_tick, (_) {
        notice._told += _tick;
        left.value = notice.left;
        if (notice.left <= 0) onOver();
      });
      return clock.cancel;
    }, [done, reading.value, stays]);

    final colors = context.colors;
    return MouseRegion(
      onEnter: (_) => reading.value = true,
      onExit: (_) => reading.value = false,
      child: Semantics(
        container: true,
        liveRegion: true,
        child: Padding(
          padding: EdgeInsetsDirectional.fromSTEB(
            context.spacing.space3,
            context.spacing.space2,
            notice.undo == null && onDismiss == null
                ? context.spacing.space4
                : context.spacing.space2,
            context.spacing.space2,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _NoticeMark(
                problem: notice.problem,
                left: stays ? 1 : left.value,
              ),
              SizedBox(width: context.spacing.space3),
              Flexible(
                child: Text(
                  notice.message,
                  style: Theme.of(context).textTheme.bodyMedium!
                      .copyWith(color: colors.contentPrimary),
                ),
              ),
              if (notice.undo != null) ...[
                SizedBox(width: context.spacing.space3),
                Button(
                  label: "Undo",
                  size: ButtonSize.small,
                  color: colors.accent,
                  // In the corner the keys belong to what was done since.
                  command: onDismiss == null ? GeneralCommands.undo : null,
                  onPressed: onUndo,
                ),
              ],
              if (onDismiss != null)
                Button.icon(
                  label: "Dismiss",
                  icon: const Icon(Icons.close_rounded),
                  size: ButtonSize.small,
                  onPressed: onDismiss,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Tells at a glance how it went: a check that draws itself, or a mark that
/// shakes. The ring around it empties as the notice is about to leave.
class _NoticeMark extends HookWidget {
  const _NoticeMark({required this.problem, required this.left});

  final bool problem;
  final double left;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final colors = context.colors;
    final lands = useAnimationController(
      duration: const Duration(milliseconds: 520),
      initialValue: still ? 1 : 0,
    );
    useEffect(() {
      lands.forward();
      return null;
    }, const []);
    return CustomPaint(
      size: const Size.square(24),
      painter: _MarkPainter(
        lands: lands,
        problem: problem,
        left: left,
        color: problem ? colors.contentDanger : colors.contentSuccess,
      ),
    );
  }
}

final class _MarkPainter extends CustomPainter {
  _MarkPainter({
    required this.lands,
    required this.problem,
    required this.left,
    required this.color,
  }) : super(repaint: lands);

  final Animation<double> lands;
  final bool problem;
  final double left;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final middle = size.center(Offset.zero);
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final ring = Rect.fromCircle(center: middle, radius: 11);
    canvas
      ..drawOval(ring, line..color = color.withValues(alpha: 0.22))
      ..drawArc(
        ring,
        -pi / 2 + 2 * pi * (1 - left),
        2 * pi * left,
        false,
        line..color = color,
      );
    line.strokeWidth = 2.4;
    final along = const Interval(0.2, 1).transform(lands.value);
    if (problem) {
      final shake = sin(along * pi * 6) * (1 - along) * 2.5;
      canvas
        ..translate(shake, 0)
        ..drawLine(
          middle - const Offset(0, 5),
          middle + const Offset(0, 1),
          line,
        )
        ..drawCircle(middle + const Offset(0, 5), 1.5, Paint()..color = color);
      return;
    }
    final check = Path()
      ..moveTo(middle.dx - 4.5, middle.dy + 0.5)
      ..lineTo(middle.dx - 1.2, middle.dy + 3.8)
      ..lineTo(middle.dx + 5, middle.dy - 3.5);
    for (final stroke in check.computeMetrics()) {
      canvas.drawPath(
        stroke.extractPath(0, stroke.length * Curves.easeOut.transform(along)),
        line,
      );
    }
  }

  @override
  bool shouldRepaint(_MarkPainter old) =>
      old.problem != problem || old.left != left || old.color != color;
}

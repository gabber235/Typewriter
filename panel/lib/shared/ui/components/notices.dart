import "package:typewriter_panel/typewriter_panel.dart";

part "notices.g.dart";

/// Something that happened, told to the person at the bottom of the window.
@immutable
final class Notice {
  const Notice._(this.message, {required this.problem, this.undo});

  final String message;

  /// Whether something went wrong.
  final bool problem;

  /// Takes back what happened.
  final VoidCallback? undo;

  /// Time to notice it, to read each letter, and to think about undoing it.
  Duration get stays => Duration(
    milliseconds: (problem || undo != null ? 4000 : 2000) + 55 * message.length,
  );
}

/// What the panel tells at the bottom of the window, oldest first.
///
/// Only for what has no place of its own on screen: a key, a menu that closed,
/// or an answer that came late. A [Button] tells at the button how its action
/// went, see [Button.doneLabel] and [ToldFailure], and a field tells its own
/// problems.
@Riverpod(keepAlive: true)
class Notices extends _$Notices {
  /// More at once would cover the page, and nobody reads them all.
  static const _most = 3;

  @override
  List<Notice> build() => const [];

  /// The notices of the panel around [context]. They outlive that place, for an
  /// answer that may come after it is gone.
  static Notices of(BuildContext context) => ProviderScope.containerOf(
    context,
    listen: false,
  ).read(noticesProvider.notifier);

  /// Tells that something was done. With [undo] it offers to take that back,
  /// which replaces the offer before: only the last thing done can be undone.
  void done(String message, {VoidCallback? undo}) =>
      _tell(Notice._(message, problem: false, undo: undo));

  /// Tells that something went wrong.
  void problem(String message) => _tell(Notice._(message, problem: true));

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

/// Shows the [Notices] over [child].
class NoticeBoard extends HookConsumerWidget {
  const NoticeBoard({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notices = ref.watch(noticesProvider);
    // One that left the list still has to leave the screen.
    final onScreen = useRef(<Notice>[]);
    final gone = useState(0);
    final reading = useState(false);
    onScreen.value = [
      ...onScreen.value,
      for (final notice in notices)
        if (!onScreen.value.contains(notice)) notice,
    ];
    return Stack(
      fit: StackFit.passthrough,
      children: [
        child,
        Positioned.fill(
          child: SafeArea(
            minimum: EdgeInsets.fromLTRB(
              context.spacing.space4,
              context.spacing.space4,
              context.spacing.space4,
              context.isMobile ? context.spacing.space4 : 56,
            ),
            child: Align(
              alignment: Alignment.bottomCenter,
              child: MouseRegion(
                opaque: false,
                hitTestBehavior: HitTestBehavior.deferToChild,
                onEnter: (_) => reading.value = true,
                onExit: (_) => reading.value = false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final notice in onScreen.value)
                      _NoticeCard(
                        key: ObjectKey(notice),
                        notice: notice,
                        leaving: !notices.contains(notice),
                        waits: reading.value,
                        onDismiss: () =>
                            ref.read(noticesProvider.notifier).dismiss(notice),
                        onGone: () {
                          onScreen.value = [...onScreen.value]..remove(notice);
                          gone.value++;
                        },
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// One notice. It rises from the edge, makes room for the next by itself, and
/// sinks back after a person had time to read it.
class _NoticeCard extends HookWidget {
  const _NoticeCard({
    required this.notice,
    required this.leaving,
    required this.waits,
    required this.onDismiss,
    required this.onGone,
    super.key,
  });

  final Notice notice;
  final bool leaving;

  /// Whether a person is reading the notices, so that none may leave.
  final bool waits;
  final VoidCallback onDismiss;
  final VoidCallback onGone;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final stays = MediaQuery.accessibleNavigationOf(context);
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
    useEffect(() {
      if (leaving || waits || stays) return null;
      final read = Timer(notice.stays, onDismiss);
      return read.cancel;
    }, [leaving, waits, stays]);

    final colors = context.colors;
    final radius = context.shapes.largeBorderRadius;
    final ink = notice.problem ? colors.contentDanger : colors.contentSuccess;
    final card = Semantics(
      container: true,
      liveRegion: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.surfaceEmphasized,
          borderRadius: radius,
          boxShadow: [
            BoxShadow(
              color: colors.shadow.withValues(
                alpha: context.isDarkMode ? 0.4 : 0.18,
              ),
              blurRadius: 24,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Padding(
          padding: EdgeInsetsDirectional.fromSTEB(
            context.spacing.space4,
            context.spacing.space2,
            context.spacing.space2,
            context.spacing.space2,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _NoticeMark(problem: notice.problem, color: ink),
              SizedBox(width: context.spacing.space3),
              Flexible(
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    vertical: context.spacing.space1,
                  ),
                  child: Text(
                    notice.message,
                    style: Theme.of(context).textTheme.bodyMedium!
                        .copyWith(color: colors.contentPrimary),
                  ),
                ),
              ),
              SizedBox(width: context.spacing.space3),
              if (notice.undo case final undo?)
                Button(
                  label: "Undo",
                  icon: const Icon(Icons.undo_rounded),
                  size: ButtonSize.small,
                  color: colors.accent,
                  onPressed: () {
                    onDismiss();
                    undo();
                  },
                ),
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
            alignment: Alignment.topCenter,
            heightFactor: Curves.easeOutCubic.transform(along),
            child: Transform.translate(
              offset: Offset(0, still ? 0 : (1 - risen) * 40 + pulled.value),
              child: Transform.scale(
                scale: still ? 1 : 0.92 + 0.08 * risen,
                child: child,
              ),
            ),
          ),
        );
      },
      child: GestureDetector(
        onVerticalDragUpdate: (drag) =>
            pulled.value = max(0, pulled.value + drag.delta.dy),
        onVerticalDragEnd: (drag) {
          if (pulled.value > 24 || (drag.primaryVelocity ?? 0) > 300) {
            onDismiss();
          } else {
            pulled.value = 0;
          }
        },
        child: Padding(
          padding: EdgeInsets.only(top: context.spacing.space2),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: card,
          ),
        ),
      ),
    );
  }
}

/// Tells at a glance how it went: a check that lands, or a mark that shakes.
class _NoticeMark extends HookWidget {
  const _NoticeMark({required this.problem, required this.color});

  final bool problem;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final lands = useAnimationController(
      duration: const Duration(milliseconds: 620),
    );
    useEffect(() {
      lands.forward();
      return null;
    }, const []);
    return AnimatedBuilder(
      animation: lands,
      builder: (context, child) {
        if (still) return child!;
        final along = const Interval(0.25, 1).transform(lands.value);
        return Transform.translate(
          offset: Offset(
            problem ? sin(along * pi * 6) * (1 - along) * 3 : 0,
            0,
          ),
          child: Transform.scale(
            scale: problem
                ? 1
                : 0.4 + 0.6 * Curves.easeOutBack.transform(along),
            child: child,
          ),
        );
      },
      child: Icon(
        problem ? Icons.error_rounded : Icons.check_circle_rounded,
        size: 20,
        color: color,
      ),
    );
  }
}

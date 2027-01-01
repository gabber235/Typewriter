import "package:typewriter_panel/typewriter_panel.dart";

/// Gates authenticated route content on the panel's NATS lifecycle.
///
/// Unauthenticated content passes through so the sign in route remains usable.
/// Authenticated routes stay mounted while connection status blocks access:
///
/// * The first connection blocks input at once, and covers the page once the
///   wait is long enough for a [LoadingScreen].
/// * A page that loses its connection stays readable behind
///   [ConnectionLost]. After [_readable] too much may have changed
///   without it, and [ConnectionHelp] takes its place.
/// * A connection that failed shows [ConnectionHelp] until another one works.
///
/// A lost connection comes back by itself within the NATS client. One that
/// failed is over, and only then a [RetryWait] opens another. Once the page is
/// usable again it gets the keyboard focus it had back.
class RequiredNatsConnection extends HookConsumerWidget {
  const RequiredNatsConnection({required this.child, super.key});

  /// Content shown after authentication and NATS connection succeed.
  final Widget child;

  /// How long a page without a connection is worth reading.
  static const _readable = Duration(seconds: 10);

  // A refusal can mean the service checking sign ins is still starting.
  static const _refusalPauses = [
    Duration(seconds: 5),
    Duration(seconds: 15),
    Duration(seconds: 45),
    Duration(minutes: 2),
    Duration(minutes: 4),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(
      authSessionProvider.select((session) => session.value),
    );
    final signedIn = session != null;
    final state = signedIn ? ref.watch(natsLifecycleProvider) : null;
    final client = signedIn ? ref.watch(natsProvider).value : null;
    if (signedIn) ref.watch(organizationPresenceProvider);

    final current = useMemoized(() {
      ConnectionProblem of(NatsClientException? failure) =>
          ConnectionProblem.ofConnection(
            failure,
            traceId: ref.read(natsProvider.notifier).lastTrace(),
            session: client?.connectionSession,
          );
      return switch (state) {
        NatsFailed(:final failure) ||
        NatsReconnecting(:final failure) => of(failure),
        NatsClosed() => of(null),
        NatsConnecting() || NatsConnected() || null => null,
      };
    }, [state, client]);
    final lost = state is NatsReconnecting;
    final noticed = useOverdue(waiting: lost, patience: loadingScreenDelay);
    final outdated = useOverdue(waiting: lost, patience: _readable);

    // Another attempt keeps the problem on screen until it succeeds.
    final problem = useRef<ConnectionProblem?>(null);
    if (state is NatsConnected || state == null) {
      problem.value = null;
    } else if (current != null && (!lost || outdated)) {
      problem.value = current;
    }

    void retry() => unawaited(
      // The state of the connection tells how it goes.
      ref.read(natsProvider.notifier).retry().catchError((Object _) {}),
    );
    final failed = state is NatsFailed || state is NatsClosed;
    final refused = current?.cause == ConnectionCause.signInRefused;
    final retryable = refused || (current?.cause.remedy.triesAgain ?? false);
    final wait = useRetryWait(
      failed: failed && retryable ? current : null,
      pauses: refused ? _refusalPauses : null,
      // A definitive refusal also ends any earlier scheduled retry.
      works: state is NatsConnected || state == null || (failed && !retryable),
      attempt: retry,
    );

    return LoadingDelay(
      waiting: state is NatsConnecting && problem.value == null,
      builder: (context, {required showScreen}) {
        // Unauthenticated content must remain reachable so the user can sign
        // in.
        if (!signedIn) return child;
        final cover = switch (problem.value) {
          final problem? => ConnectionHelp(
            problem: problem,
            next: wait,
            retries: problem.cause == ConnectionCause.signInRefused
                ? (wait.limitedAttempt, _refusalPauses.length)
                : null,
            trying:
                state is NatsConnecting ||
                (lost && problem.cause == ConnectionCause.signInRefused),
            onTry: wait.now,
          ),
          null when showScreen => const LoadingScreen(),
          null => null,
        };
        return SizedBox.expand(
          child: Stack(
            fit: StackFit.expand,
            children: [
              StateSwitch(
                content: _BlockableInput(
                  blocked: state is! NatsConnected,
                  child: child,
                ),
                cover: cover,
              ),
              ConnectionLost(
                lost: noticed && cover == null,
                works: state is NatsConnected,
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Keeps pointer and keyboard input away from [child] while [blocked], then
/// returns the focus it took.
///
/// The focus returns only when nothing else took it meanwhile and its owner
/// is still there on the page the user sees.
class _BlockableInput extends StatefulWidget {
  const _BlockableInput({required this.blocked, required this.child});

  final bool blocked;
  final Widget child;

  @override
  State<_BlockableInput> createState() => _BlockableInputState();
}

class _BlockableInputState extends State<_BlockableInput> {
  final _page = FocusNode(debugLabel: "Blockable input");

  /// What held the focus when the block began.
  FocusNode? _held;

  /// Where the focus went by itself when the block began.
  FocusNode? _parked;

  @override
  void didUpdateWidget(_BlockableInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.blocked == oldWidget.blocked) return;
    if (widget.blocked) {
      _held = _page.hasFocus ? FocusManager.instance.primaryFocus : null;
      if (_held == null) return;
      _afterFrame(() {
        FocusManager.instance.applyFocusChangesIfNeeded();
        _parked = FocusManager.instance.primaryFocus;
      });
    } else if (_held != null) {
      // Only after this frame can the page take focus again.
      _afterFrame(_returnFocus);
    }
  }

  void _afterFrame(VoidCallback callback) =>
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) callback();
      });

  void _returnFocus() {
    if (widget.blocked) return;
    final (held, parked) = (_held, _parked);
    _held = null;
    _parked = null;
    if (held == null || !_page.descendants.contains(held)) return;
    FocusManager.instance.applyFocusChangesIfNeeded();
    final current = FocusManager.instance.primaryFocus;
    final free =
        current == null ||
        current == parked ||
        _page.ancestors.contains(current);
    if (!free || !held.canRequestFocus || !_isOnShownPage(held)) return;

    // Focusing a desktop field selects all its text, unless the field asks
    // for the focus itself.
    final field = held.context?.findAncestorStateOfType<EditableTextState>();
    if (field != null && field.widget.focusNode == held) {
      field.requestKeyboard();
    } else {
      held.requestFocus();
    }
  }

  /// Whether no other route covers the one [node] is on, at any depth.
  bool _isOnShownPage(FocusNode node) {
    var context = node.context;
    while (context != null) {
      final route = ModalRoute.of(context);
      if (route == null) return true;
      if (!route.isCurrent) return false;
      context = route.navigator?.context;
    }
    return true;
  }

  @override
  void dispose() {
    _page.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AbsorbPointer(
    absorbing: widget.blocked,
    child: Focus(
      focusNode: _page,
      canRequestFocus: false,
      skipTraversal: true,
      includeSemantics: false,
      descendantsAreFocusable: !widget.blocked,
      child: widget.child,
    ),
  );
}

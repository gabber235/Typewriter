import "package:typewriter_panel/typewriter_panel.dart";

/// Gates authenticated route content on the panel's NATS lifecycle.
///
/// Unauthenticated content passes through so the sign in route remains usable.
/// Authenticated routes stay mounted while connection status blocks access. A
/// wait blocks input at once and leaves the page visible until the wait is long
/// enough for the [LoadingScreen]. Once the page is usable again it gets the
/// keyboard focus it had back.
/// Failure states map to safe recovery actions. The underlying exception is
/// not displayed because it may contain sensitive connection details.
class RequiredNatsConnection extends HookConsumerWidget {
  const RequiredNatsConnection({required this.child, super.key});

  /// Content shown after authentication and NATS connection succeed.
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(
      authSessionProvider.select((session) => session.value),
    );
    final signedIn = session != null;
    final connectionState = signedIn ? ref.watch(natsLifecycleProvider) : null;
    if (signedIn) ref.watch(organizationPresenceProvider);

    final waiting = connectionState?._isWaiting ?? false;
    // A retry keeps the failure on screen until the loading screen replaces
    // it, instead of showing the page behind it for a moment.
    final failure = useRef<Widget?>(null);
    if (!waiting) {
      failure.value = switch (connectionState) {
        NatsFailed(:final failure) => _ConnectionFailure(failure),
        NatsClosed() => const _ConnectionClosed(),
        _ => null,
      };
    }

    return LoadingDelay(
      waiting: waiting,
      builder: (context, {required showScreen}) {
        // Unauthenticated content must remain reachable so the user can sign
        // in.
        if (!signedIn) return child;
        final cover = showScreen ? const LoadingScreen() : failure.value;
        final covered = cover != null;
        final blocked = waiting || covered;
        return Stack(
          children: [
            Positioned.fill(
              child: Offstage(
                offstage: covered,
                child: _BlockableInput(
                  blocked: blocked,
                  child: TickerMode(enabled: !covered, child: child),
                ),
              ),
            ),
            if (cover != null) Positioned.fill(child: cover),
          ],
        );
      },
    );
  }
}

extension on NatsConnectionState {
  bool get _isWaiting => switch (this) {
    NatsConnecting() || NatsReconnecting() => true,
    NatsConnected() || NatsFailed() || NatsClosed() => false,
  };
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

/// Converts a classified NATS failure into a safe user action.
final class _ConnectionFailure extends StatelessWidget {
  const _ConnectionFailure(this.failure);

  final NatsClientException failure;

  @override
  Widget build(BuildContext context) {
    return switch (failure.kind) {
      NatsFailureKind.authentication ||
      NatsFailureKind.permission => const ErrorScreen(
        title: "Access denied",
        message: "Your session could not be authorized. Sign out, then sign in again.",
        child: SignOutButton(),
      ),
      NatsFailureKind.protocol => ErrorScreen(
        title: "Connection incompatible",
        message: "The panel could not complete the NATS protocol handshake. Retry, then report the problem if it continues.",
        child: _RetryNatsButton(),
      ),
      NatsFailureKind.unavailable ||
      NatsFailureKind.timeout ||
      NatsFailureKind.noResponders => ErrorScreen(
        title: "Server unavailable",
        message: "The Typewriter service is unavailable. Check your connection and try again.",
        child: _RetryNatsButton(),
      ),
      NatsFailureKind.closed || NatsFailureKind.unknown => ErrorScreen(
        title: "Connection failed",
        message: "The panel could not connect to Typewriter. Retry, then report the problem if it continues.",
        child: _RetryNatsButton(),
      ),
    };
  }
}

/// Presents recovery when the NATS client has closed without a retryable error.
final class _ConnectionClosed extends StatelessWidget {
  const _ConnectionClosed();

  @override
  Widget build(BuildContext context) => const ErrorScreen(
    title: "Connection closed",
    message: "The Typewriter connection was closed.",
    child: _RetryNatsButton(),
  );
}

final class _RetryNatsButton extends ConsumerWidget {
  const _RetryNatsButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Opening the new connection only starts the wait for its answer.
    return Button(
      label: "Retry",
      strength: ButtonStrength.solid,
      busyLabel: "Connecting",
      working: ref.watch(natsLifecycleProvider)._isWaiting,
      onPressed: () => ref.read(natsProvider.notifier).retry(),
    );
  }
}

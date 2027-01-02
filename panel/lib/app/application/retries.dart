import "package:typewriter_panel/typewriter_panel.dart";

part "retries.g.dart";

/// The waiting before the panel opens another connection in place of one that
/// failed.
///
/// A lost connection comes back by itself within the NATS client. One that
/// failed is over, and only then this opens another.
///
/// It follows the connection itself and not what is on screen. A hidden window
/// builds no widget, and a person who returns to it should find a working
/// panel.
@riverpod
Raw<RetryWait> connectionRetry(Ref ref) {
  final wait = RetryWait(
    () => unawaited(
      // The state of the connection tells how it goes.
      ref.read(natsProvider.notifier).retry().catchError((Object _) {}),
    ),
    onlineAgain: networkReturns(),
  );
  // A refused sign in may have used up its attempts while nobody looked.
  final window = AppLifecycleListener(
    onShow: () {
      final cause = _failureOf(ref.read(natsLifecycleProvider));
      if (cause != null && _canEndDifferently(cause)) wait.startOver();
    },
  );
  ref.onDispose(() {
    window.dispose();
    wait.dispose();
  });

  // A new connection can fail the same way as the one before it.
  (NatsClient?, NatsConnectionState)? last;
  void follow() {
    final state = ref.read(natsLifecycleProvider);
    final current = (ref.read(natsProvider).value, state);
    if (current == last) return;
    last = current;
    final cause = _failureOf(state);
    if (cause == null) {
      if (state is NatsConnected) wait.succeeded();
    } else if (_canEndDifferently(cause)) {
      wait.failed(
        pauses: cause == ConnectionCause.signInRefused
            ? refusedSignInPauses
            : null,
      );
    } else {
      // A definitive refusal also ends any earlier scheduled retry.
      wait.succeeded();
    }
  }

  ref
    ..listen(natsProvider, (_, _) => follow())
    ..listen(natsLifecycleProvider, (_, _) => follow());
  follow();
  return wait;
}

/// Why the connection in [state] is over, or null while it is not.
ConnectionCause? _failureOf(NatsConnectionState state) => switch (state) {
  NatsFailed(:final failure) => ConnectionProblem.ofConnection(failure).cause,
  NatsClosed() => ConnectionProblem.ofConnection(null).cause,
  NatsConnected() || NatsConnecting() || NatsReconnecting() => null,
};

bool _canEndDifferently(ConnectionCause cause) =>
    cause == ConnectionCause.signInRefused || cause.remedy.triesAgain;

/// The pauses after a refused sign in. A refusal can mean the service checking
/// sign ins is still starting.
const refusedSignInPauses = [
  Duration(seconds: 5),
  Duration(seconds: 15),
  Duration(seconds: 45),
  Duration(minutes: 2),
  Duration(minutes: 4),
];

/// What the panel loads for each step of its start.
extension StartupStepSource on StartupStep {
  ProviderListenable<AsyncValue<Object?>> get value => switch (this) {
    .tracing => panelTelemetryProvider,
    .credentials => sentinelCredentialsProvider,
    // The session carries the user and the token together, so nothing below the
    // start sees one without the other.
    .session => authSessionProvider,
  };

  /// The provider whose reload recovers [value].
  ProviderOrFamily get owner => switch (this) {
    .tracing => panelTelemetryProvider,
    .credentials => sentinelCredentialsProvider,
    .session => authProvider,
  };
}

/// The waiting before the panel loads again what failed of its start, also
/// after the start and while the window is hidden, see [connectionRetry].
@riverpod
Raw<RetryWait> startupRetry(Ref ref) {
  final wait = RetryWait(() {
    for (final step in StartupStep.values) {
      if (ref.read(step.value).hasError) ref.invalidate(step.owner);
    }
  }, onlineAgain: networkReturns());
  ref.onDispose(wait.dispose);

  StackTrace? last;
  void follow() {
    final broken = [
      for (final step in StartupStep.values)
        if (ref.read(step.value) case final value when value.hasError)
          (step, value),
    ];
    if (broken.isEmpty) return wait.succeeded();
    // A reload keeps the previous error until it ends.
    if (broken.any((it) => it.$2.isLoading)) {
      last = null;
      return;
    }
    final blocking = broken.where((it) => !it.$2.hasValue).firstOrNull;
    final triesAgain =
        blocking == null ||
        ConnectionProblem.ofStartup(
          blocking.$1,
          blocking.$2.error!,
        ).cause.remedy.triesAgain;
    final failure = broken.first.$2.stackTrace;
    if (!triesAgain || identical(failure, last)) return;
    last = failure;
    wait.failed();
  }

  for (final step in StartupStep.values) {
    ref.listen(step.value, (_, _) => follow());
  }
  follow();
  return wait;
}

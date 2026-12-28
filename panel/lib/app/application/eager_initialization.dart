import "package:typewriter_panel/typewriter_panel.dart";

/// Resolves global startup dependencies before exposing the application shell.
///
/// Telemetry, the sentinel credentials and the identity provider session load
/// together. The session is null when nobody is signed in. Until each of them
/// arrived once, waiting and failure are rendered locally, so the router never
/// evaluates guards against partial startup state. After that the shell stays:
/// a reload, even a failed one, never takes the page and its unsaved input
/// away.
class EagerInitialization extends HookConsumerWidget {
  const EagerInitialization({required this.child, super.key});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Each value with the provider whose reload recovers it.
    final missing = <(AsyncValue<Object?>, ProviderOrFamily)>[
      (ref.watch(panelTelemetryProvider), panelTelemetryProvider),
      (ref.watch(sentinelCredentialsProvider), sentinelCredentialsProvider),
      // The session carries the user and the token together, so nothing
      // below this boundary sees one without the other.
      (ref.watch(authSessionProvider), authProvider),
    ].where((dependency) => !dependency.$1.hasValue).toList();

    // A reload keeps the previous error, also while automatic retries run, so
    // the stack trace tells the failure the user retried from a new one.
    final retried = useState(const <StackTrace>{});
    final failures = [
      for (final (value, _) in missing)
        if (value.hasError &&
            !(value.isLoading && retried.value.contains(value.stackTrace)))
          value.error!,
    ];
    final lastFailure = useRef<Object?>(null);
    if (failures.isNotEmpty) lastFailure.value = failures.first;

    void retry() {
      retried.value = {for (final (value, _) in missing) ?value.stackTrace};
      for (final (value, owner) in missing) {
        if (value.hasError) ref.invalidate(owner);
      }
    }

    final waiting = missing.isNotEmpty && failures.isEmpty;
    return LoadingDelay(
      waiting: waiting,
      builder: (context, {required showScreen}) {
        // A retried failure stays until its reload succeeds or takes long.
        final failure = lastFailure.value;
        final cover = switch (showScreen) {
          true => const LoadingScreen(title: "Authenticating User"),
          false when failure != null => ErrorScreen(
            details: "$failure",
            action: Button(
              label: "Retry",
              strength: ButtonStrength.solid,
              busyLabel: "Retrying",
              working: waiting,
              onPressed: retry,
            ),
          ),
          false => null,
        };
        return _StartupGround(
          child: StateSwitch(
            content: missing.isEmpty ? child : null,
            cover: missing.isEmpty
                ? null
                : _StartupShell(
                    child: StateSwitch(content: null, cover: cover),
                  ),
          ),
        );
      },
    );
  }
}

/// Lies below the startup and the app. While one makes way for the other both
/// are partly there, and the window behind them would shine through.
class _StartupGround extends HookConsumerWidget {
  const _StartupGround({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final brightness = switch (ref.watch(appearanceProvider)) {
      ThemeMode.light => Brightness.light,
      ThemeMode.dark => Brightness.dark,
      ThemeMode.system => MediaQuery.platformBrightnessOf(context),
    };
    final theme = useMemoized(() => buildTheme(brightness), [brightness]);
    return ColoredBox(color: theme.scaffoldBackgroundColor, child: child);
  }
}

/// The app around what startup shows, in the theme the user chose.
///
/// Every startup state uses it, the empty canvas of a short wait included, so
/// moving between them keeps one background.
class _StartupShell extends HookConsumerWidget {
  const _StartupShell({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // A theme that is built again counts as another one, and the app would
    // fade towards it.
    final light = useMemoized(() => buildTheme(Brightness.light));
    final dark = useMemoized(() => buildTheme(Brightness.dark));
    return MaterialApp(
      title: "Typewriter",
      debugShowCheckedModeBanner: false,
      theme: light,
      darkTheme: dark,
      themeMode: ref.watch(appearanceProvider),
      builder: (context, child) => Responsive(child: child!),
      home: Scaffold(body: SizedBox.expand(child: child)),
    );
  }
}

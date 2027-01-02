import "package:typewriter_panel/typewriter_panel.dart";

/// Resolves global startup dependencies before exposing the application shell.
///
/// Telemetry, the sentinel credentials and the identity provider session load
/// together. The session is null when nobody is signed in. Until each of them
/// arrived once, waiting and failure are rendered locally, so the router never
/// evaluates guards against partial startup state. After that the shell stays:
/// a reload, even a failed one, never takes the page and its unsaved input
/// away.
///
/// One [RetryWait] loads whatever failed again, also after the start. Riverpod
/// leaves these providers alone, see [noAutomaticRetry].
class EagerInitialization extends HookConsumerWidget {
  const EagerInitialization({required this.child, super.key});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Each value with the provider whose reload recovers it.
    final dependencies = <(StartupStep, AsyncValue<Object?>, ProviderOrFamily)>[
      (
        StartupStep.tracing,
        ref.watch(panelTelemetryProvider),
        panelTelemetryProvider,
      ),
      (
        StartupStep.credentials,
        ref.watch(sentinelCredentialsProvider),
        sentinelCredentialsProvider,
      ),
      // The session carries the user and the token together, so nothing
      // below this boundary sees one without the other.
      (StartupStep.session, ref.watch(authSessionProvider), authProvider),
    ];
    // A reload keeps the previous error until it ends.
    final broken = dependencies.where((it) => it.$2.hasError).toList();
    final trying = broken.any((it) => it.$2.isLoading);
    final missing = dependencies.where((it) => !it.$2.hasValue).toList();

    final first = broken.where(missing.contains).firstOrNull;
    final problem = useMemoized(
      () => first == null
          ? null
          : ConnectionProblem.ofStartup(first.$1, first.$2.error!),
      [first?.$1, first?.$2.stackTrace],
    );

    final wait = useRetryWait(
      failed: trying || !(problem?.cause.remedy.triesAgain ?? true)
          ? null
          : broken.firstOrNull?.$2.stackTrace,
      works: broken.isEmpty,
      attempt: () {
        for (final (_, value, owner) in dependencies) {
          if (value.hasError) ref.invalidate(owner);
        }
      },
    );

    return LoadingDelay(
      waiting: missing.isNotEmpty && problem == null,
      builder: (context, {required showScreen}) {
        final cover = switch (problem) {
          final problem? => ConnectionHelp(
            problem: problem,
            next: wait,
            trying: trying,
            onTry: wait.now,
          ),
          null when showScreen => const LoadingScreen(),
          null => null,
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
///
/// Both are whole apps, each with a text direction inside. The order in which the
/// keyboard goes through them needs one around both.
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
    return Directionality(
      textDirection: TextDirection.ltr,
      child: ColoredBox(color: theme.scaffoldBackgroundColor, child: child),
    );
  }
}

/// The app around what startup shows, in the theme the user chose.
///
/// Every startup state uses it, the empty canvas of a short wait included, so
/// moving between them keeps one background.
///
/// It has no navigator. One would take over the browser's history and be handed
/// the link the user opened, which only the panel's router knows.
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
      builder: (context, _) => Responsive(
        child: Overlay.wrap(
          child: Scaffold(
            body: WindowFrame(child: SizedBox.expand(child: child)),
          ),
        ),
      ),
    );
  }
}

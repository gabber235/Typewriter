import "package:typewriter_panel/typewriter_panel.dart";

part "connection_help.g.dart";

/// How the panel loads the version of itself that the server has now, or null
/// where a person has to install it.
@riverpod
VoidCallback? panelReload(Ref ref) => kIsWeb ? reloadPanel : null;

/// The waiting between the attempts of something that fails, for as long as
/// the widget lives.
///
/// [failed] tells one failed attempt from the next, and is null while nothing
/// failed or trying again makes no sense. Once it [works] the pauses start
/// over.
RetryWait useRetryWait({
  required Object? failed,
  required bool works,
  required VoidCallback attempt,
  List<Duration>? pauses,
}) {
  final latest = useRef(attempt)..value = attempt;
  final wait = useMemoized(
    () => RetryWait(() => latest.value(), onlineAgain: networkReturns()),
  );
  useEffect(() => wait.dispose, [wait]);
  useEffect(() {
    if (works) wait.succeeded();
    if (failed != null) wait.failed(pauses: pauses);
    return null;
  }, [wait, failed, works, pauses]);
  return wait;
}

/// Stands where the panel would be while it cannot get going: what happened,
/// what gets a person out of here, and what to send us when nothing does.
///
/// While the panel tries again the page stays as it is, so nobody loses the
/// line they read.
class ConnectionHelp extends ConsumerWidget implements ArrivesInParts {
  ConnectionHelp({
    required this.problem,
    required this.next,
    required this.trying,
    required this.onTry,
    this.retries,
  }) : super(key: ValueKey(problem.cause.remedy));

  final ConnectionProblem problem;
  final (int, int)? retries;

  /// The moment of the next attempt, or null when nobody can tell.
  final ValueListenable<DateTime?> next;

  /// Whether the attempt that [onTry] starts runs already.
  final bool trying;
  final VoidCallback onTry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final remedy = problem.cause.remedy;
    final unsaved = ref.watch(
      localWorkProvider.select((state) => state.blocksNavigation),
    );
    final reload = ref.watch(panelReloadProvider);
    if (retries case (final attempt, final total)) {
      return _refusal(context, attempt, total, unsaved: unsaved);
    }
    final (title, text) = switch (remedy) {
      ConnectionRemedy.wait => (
        "Typewriter can't be reached",
        "Your internet connection may be gone, or our server is down."
            "${unsaved ? " Your unsaved changes are safe as long as you "
                      "keep this open." : ""}",
      ),
      ConnectionRemedy.signIn => (
        "Sign in again",
        "Typewriter no longer accepts your sign in."
            "${unsaved ? " You have unsaved changes, and signing in again "
                      "loses them." : " Everything you did is saved."}",
      ),
      ConnectionRemedy.update when reload != null => (
        "Reload for the new version",
        "Typewriter was updated while this page was still the old version.",
      ),
      ConnectionRemedy.update => (
        "Update Typewriter",
        "This panel is too old for our server. Get the newest version and "
            "install it over this one, then open it again. Your work is safe on the server.",
      ),
      ConnectionRemedy.unknown => (
        "Typewriter could not start",
        "Something went wrong that we did not expect. If it keeps happening, "
            "send us the details below.",
      ),
    };
    return StandIn(
      title: title,
      act: _actOf(remedy, trying: trying),
      text: text,
      // The panel stands there the way it did while it loaded.
      behind: const PanelSample(),
      more: remedy.triesAgain ? _NextAttempt(next) : null,
      actions: [
        Column(
          mainAxisSize: MainAxisSize.min,
          spacing: context.spacing.space5,
          children: [
            if (remedy.triesAgain)
              Button(
                label: "Try now",
                strength: ButtonStrength.solid,
                busyLabel: "Connecting",
                working: trying,
                onPressed: onTry,
              )
            else if (remedy == ConnectionRemedy.signIn)
              _SignInAgain(losesWork: unsaved)
            else if (reload != null)
              Button(
                label: "Reload",
                strength: ButtonStrength.solid,
                onPressed: reload,
              )
            else
              Button(
                label: "Get the newest version",
                icon: const Icones(MaterialSymbols.open_in_new_rounded),
                strength: ButtonStrength.solid,
                onPressed: AppConfig.downloads.launchExternally,
              ),
            _Reference(problem),
          ],
        ),
      ],
    );
  }

  Widget _refusal(
    BuildContext context,
    int attempt,
    int total, {
    required bool unsaved,
  }) {
    final stopped = !trying && next.value == null;
    final spacing = context.spacing;
    final theme = Theme.of(context).textTheme;
    final secondary = Surface.secondaryForegroundOf(context);
    final message = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          stopped ? "We couldn’t sign you in" : "We’ll try again for you",
          style: theme.headlineMedium,
        ),
        SizedBox(height: spacing.space3),
        Text(
          "Your sign in was refused.\nTypewriter may still be starting.\n"
          "${unsaved ? "You have unsaved changes. Signing in again loses them." : "Your work is saved."}",
          style: theme.bodyLarge?.copyWith(color: secondary),
        ),
        SizedBox(height: spacing.space6),
        if (stopped)
          Text("Stopped after $total retries", style: theme.titleMedium)
        else
          SizedBox(
            width: double.infinity,
            child: _NextAttempt(
              next,
              label: attempt == 0 ? "Trying again" : "Retry $attempt of $total",
            ),
          ),
        SizedBox(height: spacing.space2),
        Row(
          spacing: spacing.space1,
          children: [
            for (var i = 0; i < total; i++)
              Expanded(
                child: Container(
                  height: 6,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(4),
                    color: stopped
                        ? secondary
                        : i < attempt
                        ? context.colors.brand
                        : context.colors.contentPrimary.withValues(alpha: 0.12),
                  ),
                ),
              ),
          ],
        ),
        SizedBox(height: spacing.space6),
        SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: spacing.space3,
            runSpacing: spacing.space2,
            children: [
              _SignInAgain(losesWork: unsaved, primary: stopped),
              _Reference(problem),
            ],
          ),
        ),
      ],
    );
    return PlaceBuilder(
      builder: (context, place) {
        final wide = place.maxWidth >= 680;
        final figure = SizedBox.fromSize(
          size: TypewriterCharacter.within(
            Size(
              place.maxWidth * (wide ? 0.4 : 0.7),
              place.maxHeight * (wide ? 0.7 : 0.32),
            ),
            most: wide ? 340 : 200,
          ),
          child: TypewriterCharacter(
            doing: stopped
                ? TypewriterAct.disconnected
                : TypewriterAct.reconnecting,
          ),
        );
        return Stack(
          fit: StackFit.expand,
          children: [
            const CoverShapes(child: Ghost(child: PanelSample())),
            Center(
              child: SingleChildScrollView(
                primary: false,
                padding: EdgeInsets.all(spacing.space5),
                child: ClearPatch(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: wide ? 880 : 420),
                    child: Flex(
                      direction: wide ? Axis.horizontal : Axis.vertical,
                      mainAxisSize: MainAxisSize.min,
                      spacing: wide ? spacing.space10 : spacing.space3,
                      children: [
                        if (wide || place.maxHeight >= 480) figure,
                        if (wide) Expanded(child: message) else message,
                      ],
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

  /// What the typewriter does about it.
  static TypewriterAct _actOf(
    ConnectionRemedy remedy, {
    required bool trying,
  }) => switch (remedy) {
    ConnectionRemedy.wait when trying => TypewriterAct.reconnecting,
    ConnectionRemedy.wait => TypewriterAct.disconnected,
    ConnectionRemedy.signIn => TypewriterAct.locked,
    ConnectionRemedy.update => TypewriterAct.updating,
    ConnectionRemedy.unknown => TypewriterAct.failed,
  };
}

/// Tells that the panel tries again by itself, and when.
///
/// Only the seconds come and go. The words before them stay where they are.
class _NextAttempt extends HookWidget {
  const _NextAttempt(this.next, {this.label});

  final String? label;

  final ValueListenable<DateTime?> next;

  static String _in(int seconds) => " in $seconds s";

  @override
  Widget build(BuildContext context) {
    final moment = useValueListenable(next);
    final ticks = useState(0);
    useTimer(const Duration(milliseconds: 200), (_) {
      if (moment != null) ticks.value++;
    }, keys: [moment]);
    final seconds = moment == null
        ? null
        : max(1, (moment.difference(clock.now()).inMilliseconds / 1000).ceil());
    final last = useRef(1);
    if (label case final label?) {
      return Wrap(
        alignment: WrapAlignment.spaceBetween,
        spacing: context.spacing.space2,
        children: [
          Text(label, style: Theme.of(context).textTheme.titleMedium),
          Text(
            seconds == null ? "now" : "in $seconds s",
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ],
      );
    }
    // The number stays while it fades.
    if (seconds != null) last.value = seconds;
    final style = Theme.of(context).textTheme.bodyMedium!.copyWith(
      color: Surface.secondaryForegroundOf(context),
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Semantics(
      label: "Typewriter tries again by itself",
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text("Trying again", style: style),
          Stack(
            children: [
              // The room of the widest number.
              Visibility.maintain(
                visible: false,
                child: Text(_in(30), style: style),
              ),
              AnimatedOpacity(
                opacity: seconds == null ? 0 : 1,
                duration: const Duration(milliseconds: 180),
                child: Text(_in(last.value), style: style),
              ),
              AnimatedOpacity(
                opacity: seconds == null ? 1 : 0,
                duration: const Duration(milliseconds: 180),
                child: Text(" now", style: style),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Leaves for the sign in page. The app below cannot show a dialog over this
/// page, so a person who loses work by it has to hold the button.
class _SignInAgain extends ConsumerWidget {
  const _SignInAgain({required this.losesWork, this.primary = true});

  final bool primary;

  final bool losesWork;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Button(
    label: "Sign in again",
    strength: primary ? ButtonStrength.solid : ButtonStrength.soft,
    busyLabel: "Signing out",
    hold: losesWork
        ? const ButtonHold.light("Your unsaved changes are lost.")
        : null,
    onPressed: () async {
      try {
        await ref.signInAgainVoluntarily(context, acceptsLoss: losesWork);
      } on Object catch (_) {
        throw const ToldFailure("Could not sign out. Please try again.");
      }
    },
  );
}

/// The code of a [problem], and everything else we need to find it.
class _Reference extends ConsumerWidget {
  const _Reference(this.problem);

  final ConnectionProblem problem;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Row(
    mainAxisSize: MainAxisSize.min,
    spacing: context.spacing.space1,
    children: [
      Text(
        problem.cause.code,
        semanticsLabel: "Code ${problem.cause.code}",
        style: Theme.of(context).textTheme.bodySmall!.technical
            .copyWith(color: Surface.secondaryForegroundOf(context)),
      ),
      Button(
        label: "Copy details",
        icon: const Icones(MaterialSymbols.content_copy_rounded),
        strength: ButtonStrength.plain,
        size: ButtonSize.small,
        color: Surface.secondaryForegroundOf(context),
        doneLabel: "Copied",
        onPressed: () => Clipboard.setData(
          ClipboardData(
            text: ref.supportDetails(
              problem: problem.supportLines,
              at: problem.at,
            ),
          ),
        ),
      ),
    ],
  );
}

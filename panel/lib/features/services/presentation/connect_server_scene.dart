part of "connect_server_guide.dart";

/// What a person sees on their own server during [step], with the typewriter
/// that lives on top of it. It says nothing that the steps do not say.
class _ServerScene extends HookWidget {
  const _ServerScene({required this.step, required this.token});

  final ConnectServerStep step;
  final _TokenMoment token;

  /// How long finding the token and celebrating last.
  static const _finds = Duration(milliseconds: 2600);
  static const _celebrates = Duration(seconds: 7);

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final folder = step == ConnectServerStep.install;
    final dropping = useAnimationController(
      duration: const Duration(milliseconds: 900),
    );
    final printing = useAnimationController(
      duration: const Duration(milliseconds: 2600),
    );
    // Each happens once. Who comes back to a step finds it done.
    useEffect(() {
      unawaited((folder ? dropping : printing).forward());
      return null;
    }, [folder]);

    // The console has the line with the token, and then a moment passed.
    final printed = useListenableSelector(
      printing,
      () => still || printing.value >= _ServerConsole.tokenPrinted,
    );
    final console = !folder && printed;
    final pointed = _useAfter(_finds, at: console, still: still);
    final connected = step == ConnectServerStep.connected;
    final partied = _useAfter(_celebrates, at: connected);
    final points = pointed
        ? TypewriterAct.pointingDown
        : printed
        ? TypewriterAct.found
        : TypewriterAct.searching;
    final act = switch (step) {
      ConnectServerStep.install => TypewriterAct.pointingDown,
      ConnectServerStep.start => points,
      ConnectServerStep.token => switch (token) {
        _TokenMoment.aside => points,
        _TokenMoment.entering => TypewriterAct.coveringEyes,
        _TokenMoment.checking => TypewriterAct.loading,
        _TokenMoment.unfinished => TypewriterAct.confused,
        _TokenMoment.refused => TypewriterAct.failed,
      },
      ConnectServerStep.connected =>
        partied ? TypewriterAct.proud : TypewriterAct.celebrating,
    };

    final spacing = context.spacing;
    return ExcludeSemantics(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 150,
            child: Align(
              // Its arrow comes down on the token and on the new file.
              alignment: const Alignment(-0.5, 0),
              child: TypewriterCharacter(doing: act),
            ),
          ),
          SurfaceContainer(
            duration: const Duration(milliseconds: 220),
            height: 216,
            decoration: BoxDecoration(
              color: context.colors.surfaceEmphasized,
              borderRadius: context.shapes.largeBorderRadius,
            ),
            child: ClipRect(
              child: Padding(
                padding: EdgeInsets.all(spacing.space4),
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  layoutBuilder: (current, leaving) =>
                      Stack(children: [...leaving, ?current]),
                  child: folder
                      ? _PluginsFolder(
                          told: still ? kAlwaysCompleteAnimation : dropping,
                        )
                      : _ServerConsole(
                          told: still ? kAlwaysCompleteAnimation : printing,
                          pointedAt:
                              console && act == TypewriterAct.pointingDown,
                          connected: connected,
                        ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Whether [time] has passed for as long as [at] holds. With [still] it has at
/// once.
bool _useAfter(Duration time, {required bool at, bool still = false}) {
  final passed = useMemoized(() => ValueNotifier(false), [at]);
  useEffect(() {
    final timer = at ? Timer(time, () => passed.value = true) : null;
    return () {
      timer?.cancel();
      passed.dispose();
    };
  }, [passed]);
  final over = useValueListenable(passed);
  return at && (still || over);
}

/// A part of the scene that comes in once [told] has reached [from].
class _Told extends StatelessWidget {
  const _Told({required this.told, required this.from, required this.child});

  final Animation<double> told;
  final double from;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final here = CurvedAnimation(
      parent: told,
      curve: Interval(from, min(1, from + 0.14), curve: Curves.easeOutCubic),
    );
    return FadeTransition(
      opacity: here,
      child: Slide(
        position: here.drive(
          Tween(begin: const Offset(0, -0.4), end: Offset.zero),
        ),
        child: child,
      ),
    );
  }
}

/// The folder a plugin goes in, with Typewriter dropping into it.
class _PluginsFolder extends StatelessWidget {
  const _PluginsFolder({required this.told});

  final Animation<double> told;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodyMedium!.technical;
    final quiet = Surface.secondaryForegroundOf(context);
    Widget row(IconData icon, String name, {Color? color, double inset = 0}) =>
        Padding(
          padding: EdgeInsets.fromLTRB(inset, 5, 0, 5),
          child: Row(
            spacing: context.spacing.space2,
            children: [
              Icon(icon, size: 18, color: color ?? quiet),
              Flexible(
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style.copyWith(color: color ?? quiet),
                ),
              ),
            ],
          ),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        row(Icons.folder_open, "Your server"),
        row(Icons.folder_open, "plugins", inset: 22),
        _Told(
          told: told,
          from: 0.45,
          child: row(
            Icons.extension,
            "Typewriter.jar",
            inset: 44,
            color: context.colors.contentBrand,
          ),
        ),
        row(Icons.folder, "world", inset: 22),
      ],
    );
  }
}

/// The console of a server that starts, in the words Typewriter prints there.
/// The token is covered, so nobody copies one that does not exist.
class _ServerConsole extends StatelessWidget {
  const _ServerConsole({
    required this.told,
    required this.pointedAt,
    required this.connected,
  });

  /// How far the console is when the line with the token is there.
  static const tokenPrinted = _tokenLine * _pace + 0.14;
  static const _tokenLine = 4;
  static const _pace = 0.16;

  final Animation<double> told;

  /// Whether the typewriter points at the line with the token.
  final bool pointedAt;
  final bool connected;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodySmall!.technical;
    final quiet = style.copyWith(color: Surface.secondaryForegroundOf(context));
    final bright = style.copyWith(color: context.colors.contentBrand);
    final lines = <InlineSpan>[
      TextSpan(text: "Starting the server", style: quiet),
      TextSpan(text: "Enabling Typewriter", style: quiet),
      const TextSpan(text: ""),
      TextSpan(text: "SERVICE REGISTRATION", style: bright),
      TextSpan(
        text: "Registration Token: ",
        style: style,
        children: [TextSpan(text: "••••••••••", style: bright)],
      ),
      TextSpan(text: "Enter this token in the Typewriter Panel", style: style),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 6,
      children: [
        for (final (index, line) in lines.indexed)
          _Told(
            told: told,
            from: index * _pace,
            child: _Marked(
              marked: pointedAt && index == _tokenLine,
              child: Text.rich(
                line,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        if (connected)
          Text(
            "Server added",
            style: style.copyWith(color: context.colors.contentSuccess),
          ),
      ],
    );
  }
}

/// A line that lights up while it is [marked], without moving.
class _Marked extends StatelessWidget {
  const _Marked({required this.marked, required this.child});

  final bool marked;
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    children: [
      Positioned.fill(
        left: -6,
        right: -6,
        top: -2,
        bottom: -2,
        child: AnimatedOpacity(
          opacity: marked ? 1 : 0,
          duration: const Duration(milliseconds: 260),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: context.colors.contentBrand.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(6),
            ),
          ),
        ),
      ),
      child,
    ],
  );
}

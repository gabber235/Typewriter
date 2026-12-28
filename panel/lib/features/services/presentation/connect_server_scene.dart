part of "connect_server_guide.dart";

/// What a person sees on their own server during [step], with the typewriter
/// that lives on top of it. It says nothing that the steps do not say.
class _ServerScene extends HookWidget {
  const _ServerScene({required this.step});

  final ConnectServerStep step;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final folder = step == ConnectServerStep.install;
    final told = useAnimationController(
      duration: Duration(milliseconds: folder ? 900 : 2600),
    );
    useEffect(() {
      if (still) {
        told.value = 1;
      } else {
        unawaited(told.forward(from: 0));
      }
      return null;
    }, [folder, still]);

    final spacing = context.spacing;
    return ExcludeSemantics(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 150,
            child: Center(
              child: TypewriterCharacter(
                doing: switch (step) {
                  ConnectServerStep.connected => TypewriterAct.succeeded,
                  ConnectServerStep.start => TypewriterAct.loading,
                  _ => TypewriterAct.idle,
                },
              ),
            ),
          ),
          SurfaceContainer(
            duration: const Duration(milliseconds: 220),
            height: 216,
            padding: EdgeInsets.all(spacing.space4),
            decoration: BoxDecoration(
              color: context.colors.surfaceEmphasized,
              borderRadius: context.shapes.largeBorderRadius,
            ),
            child: ClipRect(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                layoutBuilder: (current, leaving) =>
                    Stack(children: [...leaving, ?current]),
                child: folder
                    ? _PluginsFolder(told: told)
                    : _ServerConsole(
                        told: told,
                        connected: step == ConnectServerStep.connected,
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }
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
  const _ServerConsole({required this.told, required this.connected});

  final Animation<double> told;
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
            from: index * 0.16,
            child: Text.rich(
              line,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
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

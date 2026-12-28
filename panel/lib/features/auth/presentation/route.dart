import "package:typewriter_panel/typewriter_panel.dart";

/// Entry page for users without an authenticated panel session. It says what
/// Typewriter is, in words and in a small story next to them.
///
/// The page owns only presentation. [Auth] owns the authorization flow, allowing
/// the route to remain a simple caller of the application boundary.
@RoutePage()
class AuthPage extends HookConsumerWidget {
  const AuthPage({super.key});

  /// The largest the story gets, on a window with room to spare.
  static const _largestStory = Size(760, 860);
  static const _widestWords = 500.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final still = MediaQuery.disableAnimationsOf(context);
    // What the typewriter does instead of telling its story.
    final doing = useState<TypewriterAct?>(
      ref.read(signedOutHereProvider)
          ? TypewriterAct.sayingGoodbye
          : TypewriterAct.greeting,
    );
    useEffect(() {
      final shows = switch (doing.value) {
        TypewriterAct.greeting => const Duration(milliseconds: 2300),
        TypewriterAct.sayingGoodbye ||
        TypewriterAct.failed => const Duration(seconds: 5),
        _ => null,
      };
      if (shows == null) return null;
      final story = Timer(
        still && doing.value == TypewriterAct.greeting ? Duration.zero : shows,
        () => doing.value = null,
      );
      return story.cancel;
    }, [doing.value, still]);

    final signingIn = useButtonController();
    Future<void> signIn() async {
      doing.value = TypewriterAct.loading;
      // The page can be gone once somebody is signed in.
      final signedOutHere = ref.read(signedOutHereProvider.notifier);
      var ended = TypewriterAct.failed;
      try {
        await ref.read(authProvider.notifier).signIn();
        signedOutHere.signedIn();
        ended = TypewriterAct.succeeded;
      } on Object catch (error) {
        debugPrint("Signing in failed: ${error.runtimeType}");
        throw const ToldFailure("Could not sign in. Please try again.");
      } finally {
        if (context.mounted) doing.value = ended;
      }
    }

    final story = ConstrainedBox(
      constraints: BoxConstraints.loose(_largestStory),
      child: StoryStage(doing: doing.value),
    );
    final space = context.spacing;
    return ManagedActionSet(
      shortcuts: [
        ActionShortcut(
          command: ItemCommands.mainAction,
          label: "Sign in",
          priority: 1,
          onInvoke: (_) => signingIn.press(),
        ),
      ],
      child: LayoutBuilder(
        builder: (context, constraints) {
          final wide =
              constraints.maxWidth >= 640 &&
              constraints.maxWidth > constraints.maxHeight;
          final words = _Pitch(
            centered: !wide,
            large: constraints.maxWidth >= 1100,
            action: Button(
              label: "Sign in",
              strength: ButtonStrength.solid,
              busyLabel: "Signing in",
              size: ButtonSize.large,
              command: ItemCommands.mainAction,
              controller: signingIn,
              autofocus: true,
              onPressed: signIn,
            ),
          );
          if (wide) {
            final edge = constraints.maxWidth >= 1100
                ? space.space12
                : space.space6;
            return Padding(
              padding: EdgeInsets.all(edge),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                spacing: edge,
                children: [
                  Flexible(
                    flex: 4,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: _widestWords),
                      child: SingleChildScrollView(child: words),
                    ),
                  ),
                  Flexible(flex: 6, child: story),
                ],
              ),
            );
          }
          // The words take the room they need, and the story what is left.
          return Padding(
            padding: EdgeInsets.all(space.space4),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Flexible(child: story),
                SizedBox(height: space.space5),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: _widestWords,
                    maxHeight: max(0, constraints.maxHeight - space.space12),
                  ),
                  child: SingleChildScrollView(child: words),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// What Typewriter is, in one breath, and the way in.
class _Pitch extends StatelessWidget {
  const _Pitch({
    required this.centered,
    required this.large,
    required this.action,
  });

  final bool centered;
  final bool large;
  final Widget action;

  @override
  Widget build(BuildContext context) {
    final texts = Theme.of(context).textTheme;
    final align = centered ? TextAlign.center : TextAlign.start;
    final space = context.spacing;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: centered
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(
            "Give your Minecraft server a story",
            textAlign: align,
            style: large ? texts.displayLarge : texts.headlineSmall,
          ),
        ),
        SizedBox(height: large ? space.space4 : space.space2),
        Text(
          "Build quests, conversations and cutscenes in a visual editor, "
          "together with your team.",
          textAlign: align,
          style: (large ? texts.bodyLarge : texts.bodyMedium)!.copyWith(
            color: Surface.secondaryForegroundOf(context),
          ),
        ),
        SizedBox(height: large ? space.space8 : space.space4),
        action,
      ],
    );
  }
}

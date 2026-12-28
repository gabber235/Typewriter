import "package:typewriter_panel/typewriter_panel.dart";

/// Entry page for users without an authenticated panel session. It says what
/// Typewriter is, in words and in a small story next to them.
///
/// The page owns only presentation. [Auth] owns the authorization flow, allowing
/// the route to remain a simple caller of the application boundary.
@RoutePage()
class AuthPage extends HookConsumerWidget {
  const AuthPage({super.key});

  static const _widestWords = 412.0;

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
          final page = Offset.zero & constraints.biggest;
          if (wide) {
            final edge = constraints.maxWidth >= 1100
                ? space.space12
                : space.space6;
            final left = min(_widestWords, page.width * 0.36);
            return Stack(
              children: [
                StoryStage(
                  doing: doing.value,
                  words: AxisDirection.left,
                  world: Rect.fromLTRB(
                    edge + left * 0.82,
                    0,
                    page.right,
                    page.bottom,
                  ),
                  place: Rect.fromLTRB(
                    edge + left + edge / 2,
                    page.height * 0.05,
                    page.right - edge / 2,
                    page.bottom - edge / 2,
                  ),
                ),
                Positioned(
                  left: edge,
                  top: edge,
                  bottom: edge,
                  width: left,
                  child: Align(alignment: Alignment.centerLeft, child: words),
                ),
              ],
            );
          }
          // The words take the room they need, and the story what is left.
          return _StoryAbove(
            words: Padding(
              padding: EdgeInsets.all(space.space4),
              child: Center(
                heightFactor: 1,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: _widestWords),
                  child: words,
                ),
              ),
            ),
            story: LayoutBuilder(
              builder: (context, constraints) {
                final place = Offset.zero & constraints.biggest;
                return StoryStage(
                  doing: doing.value,
                  words: AxisDirection.down,
                  world: place,
                  place: Rect.fromLTRB(
                    8,
                    place.height * 0.05,
                    place.right - 8,
                    place.bottom - 8,
                  ),
                );
              },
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
        // Large text scrolls, so the way in is always there.
        Flexible(
          child: SingleChildScrollView(
            child: Column(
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
              ],
            ),
          ),
        ),
        SizedBox(height: large ? space.space8 : space.space4),
        action,
      ],
    );
  }
}

/// The story above the words. The words get the height they need, as long as
/// something is left of the story.
class _StoryAbove extends StatelessWidget {
  const _StoryAbove({required this.words, required this.story});

  final Widget words;
  final Widget story;

  static const _leastStory = 96.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => Column(
      children: [
        Expanded(child: story),
        ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: max(0, constraints.maxHeight - _leastStory),
          ),
          child: words,
        ),
      ],
    ),
  );
}

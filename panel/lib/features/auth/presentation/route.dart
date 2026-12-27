import "package:typewriter_panel/typewriter_panel.dart";

/// Entry page for users without an authenticated panel session.
///
/// The page owns only presentation. [Auth] owns the authorization flow, allowing
/// the route to remain a simple caller of the application boundary.
@RoutePage()
class AuthPage extends HookConsumerWidget {
  const AuthPage({super.key});

  /// The largest the character gets, on a window with room to spare.
  static const _largest = 560.0;

  /// A bit above the middle. The drawing keeps room over the character for what
  /// flies out of it, so it would look low in the exact middle.
  static const _place = Alignment(0, -0.5);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final doing = useState(TypewriterAct.idle);

    Future<void> signIn() async {
      doing.value = TypewriterAct.loading;
      var ended = TypewriterAct.failed;
      try {
        await ref.read(authProvider.notifier).signIn();
        ended = TypewriterAct.succeeded;
      } finally {
        if (context.mounted) doing.value = ended;
      }
    }

    final space = context.spacing;
    final texts = Theme.of(context).textTheme;
    return Align(
      alignment: _place,
      child: Padding(
        padding: EdgeInsets.all(space.space4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // It gives way in a low window, so the button always shows.
            Flexible(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: _largest),
                child: TypewriterCharacter(doing: doing.value),
              ),
            ),
            SizedBox(height: space.space4),
            Semantics(
              header: true,
              child: Text(
                "Your journey starts here",
                textAlign: TextAlign.center,
                style: context.isMobile
                    ? texts.headlineSmall
                    : texts.displaySmall,
              ),
            ),
            SizedBox(height: space.space6),
            Button(
              label: "Sign in",
              strength: ButtonStrength.solid,
              busyLabel: "Signing in",
              size: ButtonSize.large,
              onPressed: signIn,
            ),
          ],
        ),
      ),
    );
  }
}

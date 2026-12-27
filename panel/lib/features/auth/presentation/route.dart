import "package:typewriter_panel/typewriter_panel.dart";

/// Entry page for users without an authenticated panel session.
///
/// The page owns only presentation. [Auth] owns the authorization flow, allowing
/// the route to remain a simple caller of the application boundary.
@RoutePage()
class AuthPage extends HookConsumerWidget {
  const AuthPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return StandIn(
      title: "Your journey starts here",
      behind: const PanelSample(),
      actions: [
        Button(
          label: "Sign in",
          strength: ButtonStrength.solid,
          busyLabel: "Signing in",
          size: ButtonSize.large,
          onPressed: () => ref.read(authProvider.notifier).signIn(),
        ),
      ],
    );
  }
}

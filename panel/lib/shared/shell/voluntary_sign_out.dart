import "package:typewriter_panel/typewriter_panel.dart";

/// Signing out because a person asks for it, which never throws unsaved work
/// away without asking first.
extension VoluntarySignOut on WidgetRef {
  /// Signs out after confirming any protected local work session loss.
  Future<void> signOutVoluntarily(BuildContext context) => _leave(
    context,
    confirm: () => showWorkSessionLossConfirmation(context),
    leave: (auth) => auth.signOut(),
  );

  /// Signs out and goes on with signing in. Does nothing when that loses work
  /// which the person did not agree to lose.
  Future<void> signInAgainVoluntarily(
    BuildContext context, {
    required bool acceptsLoss,
  }) => _leave(
    context,
    confirm: () async => acceptsLoss,
    leave: (auth) => auth.signInAgain(),
  );

  Future<void> _leave(
    BuildContext context, {
    required Future<bool> Function() confirm,
    required Future<void> Function(Auth auth) leave,
  }) async {
    final auth = read(authProvider.notifier);
    final allowed = await read(workSessionLossProvider).allowScopeLoss(
      destination: const LocalWorkScope(userId: null, organizationId: null),
      confirm: confirm,
    );
    if (!allowed || !context.mounted) return;
    await leave(auth);
  }
}

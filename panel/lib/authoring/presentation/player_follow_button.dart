import "package:typewriter_panel/typewriter_panel.dart";

/// Opens in this tab what the chosen player selects in the game. The player
/// has to accept it there first, and either side can end it.
class PlayerFollowButton extends ConsumerWidget {
  const PlayerFollowButton({required this.scope, super.key});

  final AuthoringScope scope;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final follow = ref.watch(playerFollowProvider(scope));
    final following = follow.status == PlayerFollowStatus.following;
    return Tooltip(
      message: follow.label,
      child: IconButton(
        icon: Icon(
          switch (follow.status) {
            PlayerFollowStatus.idle => Icons.add_link,
            PlayerFollowStatus.invited => Icons.hourglass_empty,
            PlayerFollowStatus.following => Icons.link,
            PlayerFollowStatus.denied => Icons.link_off,
          },
          size: 18,
          semanticLabel: follow.label,
        ),
        isSelected: following,
        color: following ? context.colors.online : null,
        onPressed: follow.act,
      ),
    );
  }
}

/// The shortcuts for choosing and following a player belong to the active
/// Realm, wherever the keyboard focus is.
class PlayerShortcuts extends ConsumerWidget {
  const PlayerShortcuts({
    required this.scope,
    required this.enabled,
    required this.child,
    super.key,
  });

  final AuthoringScope? scope;
  final bool enabled;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scope = this.scope;
    final popup = scope == null
        ? null
        : ref.watch(playerSelectorPopupProvider(scope));
    final follow = scope == null
        ? null
        : ref.watch(playerFollowProvider(scope));
    final act = follow?.act;
    final active =
        enabled && ref.watch(currentInteractionModeProvider) is NormalMode;
    final actions = <ActionShortcut>[
      if (active && popup != null)
        ActionShortcut.intent(
          id: "player_choose",
          label: "Choose player",
          description: "Choose the player that actions are for",
          intent: ChoosePlayerIntent,
          priority: 10,
          onInvoke: (_) => popup.openFocused(),
        ),
      if (active && follow != null && act != null)
        ActionShortcut.intent(
          id: "player_follow",
          label: follow.status == PlayerFollowStatus.idle
              ? "Follow player"
              : "Stop following",
          description: follow.label,
          intent: FollowPlayerIntent,
          priority: 9,
          onInvoke: (_) => act(),
        ),
    ];
    return RegisteredActionShortcuts(
      shortcuts: actions,
      child: ActionSet(shortcuts: actions, child: child),
    );
  }
}

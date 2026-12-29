import "package:typewriter_panel/typewriter_panel.dart";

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
    final page = scope == null
        ? null
        : ref.watch(routedResourceProvider(scope));
    final happened =
        scope != null &&
        page != null &&
        ref.watch(
          pageXRayProvider(
            scope,
            page,
          ).select((xray) => xray?.paths.isNotEmpty ?? false),
        );
    final active =
        enabled && ref.watch(currentInteractionModeProvider) is NormalMode;
    final actions = <ActionShortcut>[
      if (active && popup != null)
        ActionShortcut(
          command: GeneralCommands.choosePlayer,
          priority: 10,
          show: false,
          onInvoke: (_) => popup.openFocused(),
        ),
      if (active && follow != null && act != null)
        ActionShortcut(
          command: GeneralCommands.followPlayer,
          label: follow.status == PlayerFollowStatus.following
              ? "Stop the X-ray"
              : "X-ray",
          priority: 9,
          onInvoke: (_) => act(),
          description: follow.label,
        ),
      if (active && happened)
        ActionShortcut(
          command: GeneralCommands.clearXRay,
          priority: 8,
          onInvoke: (ref) => clearPageXRay(ref, scope, page),
        ),
    ];
    return RegisteredActionShortcuts(
      shortcuts: actions,
      child: ActionSet(shortcuts: actions, child: child),
    );
  }
}

import "package:typewriter_panel/typewriter_panel.dart";

/// The default interaction mode that serves as the baseline experience.
///
/// The mode used when no specialized interaction owns focus.
///
/// It is the provider's initial state and the destination for dismiss and
/// cancel transitions. Its shortcuts cover directional focus movement.
/// Selection clearing belongs to `GlobalOperationShortcuts`. It also supplies
/// the app bar display for this baseline context.
class NormalMode extends InteractionMode
    with ModeDisplay, ModeShortcut, DirectionalInteractionMode {
  const NormalMode();

  @override
  String get name => "Normal";

  @override
  CommandMode get commandMode => CommandMode.normal;

  @override
  Widget buildDisplay(BuildContext context) {
    return ModeDisplayChip(
      label: "Normal",
      color: Theme.of(context).colorScheme.primary,
      backgroundColor: context.isDarkMode
          ? null
          : Theme.of(context).colorScheme.primaryContainer
                .withValues(alpha: 0.5),
    );
  }

  @override
  List<ActionShortcut> getShortcuts() => const [
    ActionShortcut.direction(
      command: NavigationCommands.moveFocus,
      priority: -11,
      onDirection: invokeCurrentModeDirection,
    ),
  ];

  @override
  Intent intentForDirection(TraversalDirection direction) =>
      DirectionalFocusIntent(direction);
}

/// Creates the shared Escape action that returns the panel to [NormalMode].
///
/// Escape first dismisses what the focused widget can dismiss below the
/// nearest [GlobalModeShortcut], such as an input field; only when nothing
/// there accepts it does the mode end.
///
/// [onInvoke] is invoked before the transition. Its returned value is ignored,
/// so asynchronous work does not delay the transition. A synchronous exception
/// prevents the transition and propagates to the action caller.
///
/// Example usage:
/// ```dart
/// class MyMode extends InteractionMode with ModeShortcut {
///   @override
///   List<ActionShortcut> getShortcuts() {
///     return [
///       // ... other shortcuts
///       escapeToNormalAction(),
///     ];
///   }
/// }
/// ```
ActionShortcut escapeToNormalAction({Function(WidgetRef ref)? onInvoke}) {
  return ActionShortcut(
    command: NavigationCommands.leaveMode,
    priority: 1000,
    onInvoke: (ref) {
      if (GlobalModeShortcut.dismissFocused()) return;
      onInvoke?.call(ref);
      ref.read(currentInteractionModeProvider.notifier).normal();
    },
  );
}

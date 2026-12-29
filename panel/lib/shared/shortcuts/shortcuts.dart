import "package:typewriter_panel/typewriter_panel.dart";

export "action_shortcuts.dart";
export "button_hold.dart";
export "adaptive_single_activator.dart";
export "command_list.dart";
export "command_press.dart";
export "commands.dart";
export "custom_keys.dart";
export "held_action.dart";
export "held_change.dart";
export "held_press.dart";
export "key_bindings.dart";
export "key_change.dart";
export "key_chord.dart";
export "leading_input.dart";
export "shortcut.dart";

/// The keys Flutter's own widgets answer, for `MaterialApp.router` and dialogs.
///
/// Replaces Flutter's default map, which differs per platform and holds keys
/// that no [Command] explains.
Map<ShortcutActivator, Intent> flutterShortcuts(KeyBindings bindings) => {
  for (final command in allCommands)
    if (command.intent case final intent?)
      for (final chord in bindings.chordsOf(command))
        for (final activator in chord.activators(repeats: command.repeats))
          activator: intent.intent,
  // The letters would type in a field; only a mode turns them into directions.
  for (final command in allCommands.whereType<DirectionCommand>())
    for (final chord in (command.keys as EditableKeys).always)
      for (final activator in chord.activators())
        activator: DirectionalFocusIntent(command.direction),
};

/// Intentionally discards the current edit, unlike [DismissIntent] which
/// leaves a field while keeping what was typed.
class CancelIntent extends Intent {
  const CancelIntent();
}

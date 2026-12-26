import "package:typewriter_panel/typewriter_panel.dart";

const _commands = [
  ItemCommands.showDetails,
  ItemCommands.create,
  FieldCommands.togglePicker,
  FieldCommands.favoriteColor,
  ItemCommands.copy,
];

/// The action "Action [i]" of priority [i], each on a command of its own,
/// running [onInvoke]. Action 0 answers E and action 1 answers N.
ActionShortcut numberedAction(int i, {ActionInvoke? onInvoke}) {
  return ActionShortcut(
    command: _commands[i],
    label: "Action $i",
    description: "Action $i description",
    priority: i,
    onInvoke: onInvoke,
  );
}

/// A focused surface offering [actions], above the action row the panel
/// shows them in, [rowWidth] or 1000 wide.
final class ActionSurface extends StatelessWidget {
  const ActionSurface(this.actions, {this.rowWidth, super.key});

  final List<ActionShortcut> actions;
  final double? rowWidth;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ManagedActionSet(
          shortcuts: actions,
          child: const Focus(
            autofocus: true,
            child: SizedBox.square(dimension: 40),
          ),
        ),
        SizedBox(width: rowWidth ?? 1000, child: const ActionRow()),
      ],
    );
  }
}

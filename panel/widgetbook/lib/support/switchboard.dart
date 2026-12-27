import "package:typewriter_panel/typewriter_panel.dart";

/// Goes to any state of what a story shows, so every change between two of them
/// can be seen. "Next" walks through all of them in order.
class Switchboard extends StatelessWidget {
  const Switchboard({
    required this.states,
    required this.state,
    required this.onChanged,
    this.more = const [],
    super.key,
  });

  /// The name of each state.
  final List<String> states;
  final int state;
  final ValueChanged<int> onChanged;

  /// Buttons for anything else that can happen.
  final List<Widget> more;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: context.spacing.space3,
    runSpacing: context.spacing.space3,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      for (final (index, name) in states.indexed)
        ToggleChip(
          label: name,
          selected: index == state,
          onChanged: (_) => onChanged(index),
        ),
      Button(
        label: "Next",
        size: ButtonSize.small,
        onPressed: () => onChanged((state + 1) % states.length),
      ),
      ...more,
    ],
  );
}

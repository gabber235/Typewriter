import "package:typewriter_panel/typewriter_panel.dart";

/// A 360 wide dropdown on "Alpha" with a disabled "Unavailable" and a "Beta"
/// choice, that takes [focusNode], followed by a "Next control" button; a
/// choice the user picks becomes the selection.
final class ChoiceDropdown extends StatelessWidget {
  const ChoiceDropdown(this.focusNode, {super.key});

  final FocusNode focusNode;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 360,
      child: HookBuilder(
        builder: (context) {
          final selected = useState("alpha");
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Dropdown<String>(
                focusNode: focusNode,
                semanticLabel: "Letter",
                selected: selected.value,
                choices: const [
                  Choice(value: "alpha", label: "Alpha"),
                  Choice(
                    value: "unavailable",
                    label: "Unavailable",
                    enabled: false,
                  ),
                  Choice(value: "beta", label: "Beta"),
                ],
                onSelected: (value) => selected.value = value,
              ),
              Button(
                label: "Next control",
                strength: ButtonStrength.plain,
                onPressed: () {},
              ),
            ],
          );
        },
      ),
    );
  }
}

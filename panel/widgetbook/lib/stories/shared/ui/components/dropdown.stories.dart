import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/press.dart";
import "package:widgetbook_workspace/support/story.dart";

const _worlds = [
  "Overworld",
  "Nether",
  "The End",
  "Harbor",
  "Capital",
  "Catacombs",
  "Frozen Pass",
  "Lighthouse",
  "Old Mine",
  "Sky Temple",
  "Sunken Library",
  "Training Grounds",
];

/// The world an entry belongs to. Once it is open, typing in the field itself
/// searches the list. The field below it shows that Tab moves on from an open
/// list.
@widgetbook.UseCase(
  name: "Dropdown",
  type: Dropdown,
  path: "Building blocks/Choices",
)
Widget dropdownUseCase(BuildContext context) {
  final enabled = context.knobs.boolean(label: "Enabled", initialValue: true);
  final long = context.knobs.boolean(label: "Long list");
  final empty = context.knobs.boolean(label: "Nothing chosen");
  return Story(
    const [],
    presses: enabled
        ? context.knobs.startsOpen([Press.first<Dropdown<String>>()])
        : const [],
    at: PanelLocation.component(
      SizedBox(
        width: 360,
        child: _WorldField(enabled: enabled, long: long, empty: empty),
      ),
    ),
  );
}

class _WorldField extends HookWidget {
  const _WorldField({
    required this.enabled,
    required this.long,
    required this.empty,
  });

  final bool enabled;
  final bool long;
  final bool empty;

  @override
  Widget build(BuildContext context) {
    final selected = useState(empty ? null : _worlds.first);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 16,
      children: [
        Dropdown<String>(
          semanticLabel: "World",
          enabled: enabled,
          selected: selected.value,
          initialization: SelectionInitializationPolicy.explicit,
          look: const FieldLook(hint: "Choose a world"),
          choices: [
            for (final world in _worlds.take(long ? _worlds.length : 5))
              Choice(
                value: world,
                label: world,
                icon: const Icon(Icons.public),
                enabled: world != "The End",
                note: world == "The End" ? "Not loaded" : null,
              ),
          ],
          onSelected: (world) => selected.value = world,
        ),
        const EditorTextField(
          semanticLabel: "Name",
          look: FieldLook(hint: "Name of the entry"),
        ),
      ],
    );
  }
}

const _roles = {
  "Owner": Colors.red,
  "Admin": Colors.orange,
  "Writer": Colors.blue,
  "Builder": Colors.green,
  "Reviewer": Colors.purple,
  "Guest": Colors.blueGrey,
};

/// The roles of a member. The list stays open while several are picked, and
/// typing searches it. Every picked role can also be taken away right in the
/// field, the last one with Backspace.
@widgetbook.UseCase(
  name: "Dropdown with several choices",
  type: MultiDropdown,
  path: "Building blocks/Choices",
)
Widget multiDropdownUseCase(BuildContext context) {
  final picked = context.knobs.object.segmented(
    label: "Selected",
    options: const [0, 2, 6],
    labelBuilder: (count) => switch (count) {
      0 => "None",
      2 => "Few",
      _ => "All",
    },
    initialOption: 2,
  );
  final narrow = context.knobs.boolean(label: "Narrow");
  final enabled = context.knobs.boolean(label: "Enabled", initialValue: true);
  return Story(
    const [],
    presses: enabled
        ? context.knobs.startsOpen([Press.first<MultiDropdown<String>>()])
        : const [],
    at: PanelLocation.component(
      SizedBox(
        width: narrow ? 240 : 420,
        child: HookBuilder(
          builder: (context) {
            final selected = useState(_roles.keys.take(picked).toList());
            return MultiDropdown<String>(
              semanticLabel: "Roles",
              enabled: enabled,
              look: const FieldLook(hint: "Choose roles"),
              choices: [
                for (final role in _roles.keys)
                  Choice(value: role, label: role, color: _roles[role]),
              ],
              selected: selected.value,
              onChanged: (roles) => selected.value = roles,
            );
          },
        ),
      ),
    ),
  );
}

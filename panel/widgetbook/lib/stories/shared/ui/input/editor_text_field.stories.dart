import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/press.dart";
import "package:widgetbook_workspace/support/story.dart";
import "package:widgetbook_workspace/support/story_groups.dart";

/// Everything a text field can have, as the form of one character.
///
/// Each part works with every other. The arrows only stand on a field and
/// Enter goes in. Once someone types, Tab carries the typing on to the next.
/// Going into a number selects it, since people replace it as a whole.
@widgetbook.UseCase(
  name: "Text field",
  type: EditorTextField,
  path: "Building blocks/Fields",
)
Widget textFieldUseCase(BuildContext context) => Story(
  const [],
  presses: [
    if (context.knobs.boolean(
      label: "In the field with different values",
      initialValue: false,
    ))
      Press.on("Walking pause"),
  ],
  at: const PanelLocation.component(_CharacterForm()),
);

class _CharacterForm extends HookWidget {
  const _CharacterForm();

  @override
  Widget build(BuildContext context) {
    final delay = useState<int?>(30);
    final speed = useState<int?>(null);
    return StoryGroups(
      width: 508,
      groups: [
        StoryGroup("Around the text: an icon, a button", [
          const EditorTextField(
            semanticLabel: "Name",
            text: "Old Fisherman",
            look: FieldLook(hint: "Name", leading: Icon(Icons.person_outline)),
          ),
          _Seconds(
            label: "Respawn delay",
            value: delay.value,
            onChanged: (value) => delay.value = value,
          ),
          EditorTextField(
            semanticLabel: "Skin",
            look: FieldLook(
              hint: "Name of a player with the skin",
              trailing: [
                Button.icon(
                  label: "Choose a skin",
                  icon: const Icon(Icons.checkroom_rounded),
                  size: ButtonSize.small,
                  onPressed: () {},
                ),
              ],
            ),
          ),
        ], stacked: true),
        StoryGroup("Below it: help, a length, a warning, a problem", [
          const EditorTextField(
            semanticLabel: "Nickname",
            text: "Fish",
            entry: TextEntry(limit: 16),
            look: FieldLook(help: "Players see this above their head"),
          ),
          const EditorTextField(
            semanticLabel: "Title",
            text: "Mr",
            look: FieldLook(warning: "This title is very short"),
          ),
          const EditorTextField(
            semanticLabel: "Identifier",
            text: "old_fisherman",
            look: FieldLook(error: "Another character already has this"),
          ),
        ], stacked: true),
        StoryGroup("Checked, and one for four characters that differ", [
          EditorTextField(
            semanticLabel: "Email",
            text: "fisherman@harbor.com",
            validator: (text) => text != null && text.contains(".")
                ? null
                : "Write the whole address, such as name@example.com",
            look: const FieldLook(
              hint: "Email",
              leading: Icon(Icons.mail_outline),
            ),
          ),
          _Seconds(
            label: "Walking pause",
            mixed: speed.value == null,
            value: speed.value,
            onChanged: (value) => speed.value = value,
          ),
        ], stacked: true),
        StoryGroup("A card at the field, with anything in it", [
          EditorTextField(
            semanticLabel: "Shop sign",
            text: "Fresh fish",
            look: FieldLook(
              leading: const Icon(Icons.storefront_outlined),
              card: Builder(
                builder: (context) => Padding(
                  padding: EdgeInsets.all(context.spacing.space3),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: context.spacing.space2,
                    children: const [
                      Icon(Icons.visibility_outlined, size: 18),
                      Text("Players read this above the door"),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ], stacked: true),
        const StoryGroup("Several lines", [
          EditorTextField(
            semanticLabel: "Greeting",
            entry: TextEntry(minLines: 3, maxLines: 6, limit: 160),
            text:
                "You there! Have you seen my lantern?\n"
                "I lost it near the old pier.",
            look: FieldLook(hint: "What do they say first?"),
          ),
        ], stacked: true),
        const StoryGroup("Not to change: read only, unavailable", [
          EditorTextField(
            semanticLabel: "Made from the name",
            readOnly: true,
            text: "old_fisherman",
            look: FieldLook(help: "Made from the name"),
          ),
          EditorTextField(
            semanticLabel: "Unavailable",
            enabled: false,
            text: "Harbor",
            look: FieldLook(leading: Icon(Icons.place_outlined)),
          ),
        ], stacked: true),
      ],
    );
  }
}

/// Whole seconds, up to an hour.
final _seconds = FieldFormat<int>.by(
  name: "number of seconds",
  entry: const TextEntry(keyboard: TextInputType.number, selectsAll: true),
  read: (text) {
    final seconds = int.tryParse(text.trim());
    if (seconds == null || seconds < 0) {
      throw const FormatException("Enter whole seconds");
    }
    return seconds;
  },
  check: (value) => value > 3600 ? "Use at most 3600 seconds" : null,
);

/// A time in whole seconds, up to an hour.
class _Seconds extends StatelessWidget {
  const _Seconds({
    required this.label,
    required this.value,
    required this.onChanged,
    this.mixed = false,
  });

  final String label;
  final int? value;

  /// Whether the selected characters differ.
  final bool mixed;
  final ValueChanged<int?> onChanged;

  @override
  Widget build(BuildContext context) => ValidatedTextField<int>(
    semanticLabel: label,
    value: value,
    mixed: mixed,
    format: _seconds,
    look: const FieldLook(leading: Icones(Ic.round_timer, size: 18)),
    onChanged: onChanged,
    onCleared: mixed ? null : () => onChanged(null),
  );
}

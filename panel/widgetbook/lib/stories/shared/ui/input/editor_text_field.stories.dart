import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/press.dart";
import "package:widgetbook_workspace/support/story.dart";

/// Everything a text field can have, as the form of one character.
///
/// Each part works with every other. The arrows only stand on a field and
/// Enter goes in. Once someone types, Tab carries the typing on to the next.
/// Going into a number selects it, since people replace it as a whole.
@widgetbook.UseCase(
  name: "Text field",
  type: EditorTextField,
  path: "Building blocks/Text fields",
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
  at: const PanelLocation.component(
    SizedBox(width: 460, child: _CharacterForm()),
  ),
);

class _CharacterForm extends HookWidget {
  const _CharacterForm();

  @override
  Widget build(BuildContext context) {
    final delay = useState<int?>(30);
    final speed = useState<int?>(null);
    return SingleChildScrollView(
      padding: EdgeInsets.all(context.spacing.space6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: context.spacing.space8,
        children: [
          _Part("Around the text: an icon, a unit, a button", [
            const EditorTextField(
              semanticLabel: "Name",
              text: "Old Fisherman",
              look: FieldLook(
                hint: "Name",
                leading: Icon(Icons.person_outline),
              ),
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
          ]),
          _Part("Below it: help, a length, a warning, a problem", [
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
          ]),
          _Part("Checked, and one for four characters that differ", [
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
              differing: [
                if (speed.value == null) ...const [
                  (owner: "Old Fisherman", value: "4 seconds"),
                  (owner: "Baker", value: "12 seconds"),
                  (owner: "Guard", value: "12 seconds"),
                  (owner: "Merchant", value: null),
                ],
              ],
              value: speed.value,
              onChanged: (value) => speed.value = value,
            ),
          ]),
          _Part("A card at the field, with anything in it", [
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
          ]),
          const _Part("Several lines", [
            EditorTextField(
              semanticLabel: "Greeting",
              entry: TextEntry(minLines: 3, maxLines: 6, limit: 160),
              text:
                  "You there! Have you seen my lantern?\n"
                  "I lost it near the old pier.",
              look: FieldLook(hint: "What do they say first?"),
            ),
          ]),
          const _Part("Not to change: read only, unavailable", [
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
          ]),
        ],
      ),
    );
  }
}

class _Part extends StatelessWidget {
  const _Part(this.title, this.fields);

  final String title;
  final List<Widget> fields;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: context.spacing.space3,
    children: [
      Text(
        title,
        style: Theme.of(context).textTheme.bodySmall
            ?.copyWith(color: context.colors.contentSecondary),
      ),
      ...fields,
    ],
  );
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
    this.differing = const [],
  });

  final String label;
  final int? value;

  /// What each selected character has, while they differ.
  final List<({String owner, String? value})> differing;
  final ValueChanged<int?> onChanged;

  @override
  Widget build(BuildContext context) => ValidatedTextField<int>(
    semanticLabel: label,
    value: value,
    mixed: differing.isNotEmpty,
    format: _seconds,
    look: FieldLook(
      leading: const Icones(Ic.round_timer, size: 18),
      trailing: const [FieldUnit("seconds")],
      card: differing.isEmpty ? null : DifferingValues(differing),
    ),
    onChanged: onChanged,
    onCleared: differing.isNotEmpty ? null : () => onChanged(null),
  );
}

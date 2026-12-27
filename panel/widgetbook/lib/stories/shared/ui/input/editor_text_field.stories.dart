import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";

/// The name of a page in every state one field can have.
@widgetbook.UseCase(
  name: "Text field",
  type: EditorTextField,
  path: "Building blocks/Text fields",
)
Widget editorTextFieldUseCase(BuildContext context) {
  final state = context.knobs.object.segmented(
    label: "State",
    options: const ["Normal", "Error", "Warning", "Read only", "Disabled"],
  );
  final icon = context.knobs.boolean(label: "Icon", initialValue: true);
  final help = context.knobs.boolean(label: "Help");
  final empty = context.knobs.boolean(label: "Empty");
  final narrow = context.knobs.boolean(label: "Narrow");
  return Story(
    const [],
    at: PanelLocation.component(
      SizedBox(
        width: narrow ? 200 : 420,
        child: EditorTextField(
          semanticLabel: "Page name",
          text: empty ? "" : "Arrival",
          readOnly: state == "Read only",
          enabled: state != "Disabled",
          look: FieldLook(
            hint: "Page name",
            help: help ? "Players never see this name" : null,
            error: state == "Error"
                ? "A page with this name already exists"
                : null,
            warning: state == "Warning" ? "This name is very short" : null,
            leading: icon ? const Icon(Icons.description_outlined) : null,
          ),
        ),
      ),
    ),
  );
}

/// Several fields after each other, to move between them with the keyboard.
/// The arrows and letters only stand on a field and Enter goes in. Once someone
/// types, Tab carries the typing on to the next field.
@widgetbook.UseCase(
  name: "Several fields",
  type: InputFieldContainer,
  path: "Building blocks/Text fields",
)
Widget severalFieldsUseCase(BuildContext context) => Story(
  const [],
  at: PanelLocation.component(
    SizedBox(
      width: 420,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 14,
        children: [
          const EditorTextField(
            semanticLabel: "Name",
            text: "Old Fisherman",
            look: FieldLook(hint: "Name", leading: Icon(Icons.person_outline)),
          ),
          EditorTextField(
            semanticLabel: "Email",
            text: "fisherman@harbor",
            validator: (text) => text != null && text.contains(".")
                ? null
                : "Write the whole address, such as name@example.com",
            look: const FieldLook(
              hint: "Email",
              leading: Icon(Icons.mail_outline),
            ),
          ),
          EditorTextField(
            semanticLabel: "Respawn delay",
            text: "30",
            keyboardType: TextInputType.number,
            selectAllOnFocus: true,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            look: const FieldLook(
              hint: "0",
              unit: "seconds",
              leading: Icon(Icons.timer_outlined),
            ),
          ),
          const EditorTextField(
            semanticLabel: "Greeting",
            singleLine: false,
            minLines: 3,
            maxLines: 6,
            maxLength: 160,
            text:
                "You there! Have you seen my lantern?\n"
                "I lost it near the old pier.",
            look: FieldLook(hint: "What does he say first?"),
          ),
          const EditorTextField(
            semanticLabel: "Identifier",
            readOnly: true,
            text: "old_fisherman",
            look: FieldLook(help: "Made from the name"),
          ),
        ],
      ),
    ),
  ),
);

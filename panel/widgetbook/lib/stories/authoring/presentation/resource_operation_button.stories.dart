import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";

@widgetbook.UseCase(
  name: "Resource action button",
  type: ResourceOperationButton,
  path: "Inspector/Actions",
)
Widget resourceOperationButtonStory(BuildContext context) {
  final enabled = context.knobs.boolean(label: "Enabled", initialValue: true);
  final longLabel = context.knobs.boolean(
    label: "Long label",
    initialValue: false,
  );
  final variant = context.knobs.object.dropdown(
    label: "Style",
    options: [
      skir.ButtonVariant.filled,
      skir.ButtonVariant.outlined,
      skir.ButtonVariant.text,
    ],
    labelBuilder: (value) => switch (value) {
      skir.ButtonVariant.filled => "Filled",
      skir.ButtonVariant.outlined => "Outlined",
      _ => "Text",
    },
  );
  final destructive = context.knobs.boolean(label: "Destructive");
  final hold = switch (context.knobs.object.dropdown(
    label: "Asks to hold",
    options: const ["No", "Shortly", "Long"],
    initialOption: "No",
  )) {
    "Shortly" => const ButtonHold.light("You can undo this.", about: "HELLO"),
    "Long" => const ButtonHold.permanent(
      "Every player starts over. This cannot be undone.",
      about: "HELLO",
    ),
    _ => null,
  };
  return Story(
    const [],
    at: PanelLocation.component(
      SizedBox(
        width: 260,
        child: ResourceOperationButton(
          presentation: skir.OperationPresentation(
            inspector: skir.OperationInspector.wrapButton(variant),
            shortcut: destructive ? skir.OperationShortcut.delete : null,
            label: longLabel
                ? "Generate dialogue variations for this selection"
                : destructive
                ? "Delete"
                : "Link with duplicate",
            description: "Run the declared operation for this selection",
            icon: destructive ? "mdi:delete-outline" : "mdi:link-variant-plus",
            tone: destructive
                ? skir.HeaderActionTone.destructive
                : skir.HeaderActionTone.neutral,
            group: destructive
                ? skir.OperationGroup.destructive
                : skir.OperationGroup.organize,
            order: 0,
          ),
          disabledReason: enabled ? null : "The inverse reference is full",
          hold: hold,
          onInvoke: () {},
        ),
      ),
    ),
  );
}

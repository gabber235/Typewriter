import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";

/// An [EmptyScreen] in its full and small sizes, with or without its action,
/// and what stands in for its animation while that loads or cannot load.
@widgetbook.UseCase(
  name: "Empty page",
  type: EmptyScreen,
  path: "Building blocks/Loading, empty and error",
)
Widget emptyScreenUseCase(BuildContext context) {
  final small = context.knobs.boolean(label: "Small", initialValue: false);
  final action = context.knobs.boolean(label: "Action", initialValue: false);
  return Story(
    context.knobs.traits("Animation", {
      "Plays": const [],
      "Still loading": [animationsStay(RiveLoading())],
      "Cannot load": [animationsStay(RiveFailed("The file is missing"))],
    }),
    at: PanelLocation.component(
      EmptyScreen(
        title: "No join codes yet",
        small: small,
        buttonText: action ? "Create join code" : null,
        onPressed: action ? () {} : null,
      ),
    ),
  );
}

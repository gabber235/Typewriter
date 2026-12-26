import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/opens_at_once.dart";
import "package:widgetbook_workspace/support/story.dart";

/// The question before someone leaves an account or organization that still
/// holds work the server does not have.
@widgetbook.UseCase(
  name: "Leaving with unsaved work",
  type: AlertDialog,
  path: "Building blocks/Menus and dialogs",
)
Widget workSessionLossUseCase(BuildContext context) => Story(
  const [],
  at: PanelLocation.component(
    OpensAtOnce(
      label: "Leave",
      open: (context) => unawaited(showWorkSessionLossConfirmation(context)),
    ),
  ),
);

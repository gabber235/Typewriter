import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/data/design_system/domain_color_showcase.dart";
import "package:widgetbook_workspace/support/story.dart";

@widgetbook.UseCase(
  name: "Colors for Books, Tags and Pages",
  type: DomainColorShowcase,
  path: "Building blocks/Colors and icons",
)
Widget domainColorShowcaseUseCase(BuildContext context) {
  return const Story([], at: PanelLocation.component(DomainColorShowcase()));
}

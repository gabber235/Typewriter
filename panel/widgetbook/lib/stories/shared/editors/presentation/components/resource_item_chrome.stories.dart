import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";

@widgetbook.UseCase(
  name: "Page item frame",
  type: ResourceItemChrome,
  path: "Library and pages/Page canvas",
)
Widget resourceItemChromeUseCase(BuildContext context) {
  final density = context.knobs.object.dropdown<ResourceItemDensity>(
    label: "Density",
    options: ResourceItemDensity.values,
    initialOption: ResourceItemDensity.row,
    labelBuilder: (value) => value.name,
  );
  final interaction = PresentationInteraction(
    selected: context.knobs.boolean(label: "Selected"),
    hovered: context.knobs.boolean(label: "Hovered"),
    routed: context.knobs.boolean(label: "Routed"),
    dropAccepted: context.knobs.boolean(label: "Drop accepted"),
    dropRejected: context.knobs.boolean(label: "Drop rejected"),
  );
  return Story(
    const [],
    at: PanelLocation.component(
      SizedBox(
        width: density == ResourceItemDensity.card ? 180 : 260,
        height: density == ResourceItemDensity.card ? 220 : null,
        child: PresentationInteractionScope(
          value: interaction,
          child: ResourceItemChrome(
            density: density,
            appearance: skir.ResourceAppearance(
              label: "The Lost Village",
              accent: const Color(0xff3f51b5).toSkirColor(),
              icon: skir.Icon.wrapIconify("material-symbols:book"),
            ),
          ),
        ),
      ),
    ),
  );
}

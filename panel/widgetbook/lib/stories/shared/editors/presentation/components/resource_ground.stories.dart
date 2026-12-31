import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";

/// What lies on a ground takes its size from the room there is.
@widgetbook.UseCase(
  name: "Ground of a card in every size",
  type: ResourceGround,
  path: "Building blocks/Colors and icons",
)
Widget resourceGroundUseCase(BuildContext context) => Story(
  const [],
  at: PanelLocation.component(
    Wrap(
      spacing: 24,
      runSpacing: 24,
      children: [
        for (final size in const [
          Size(50, 50),
          Size(200, 30),
          Size(200, 50),
          Size(250, 100),
          Size(250, 150),
        ])
          for (final flow in [ResourceFlow.goesOn, ResourceFlow.chooses])
            SizedBox.fromSize(
              size: size,
              child: ResourceGround(
                appearance: _lighthouse,
                outline: PresentationOutline(flow: flow),
                child: AdaptiveLeadingLayout(
                  gap: ResourceRoom.gap,
                  leading: ResourceMark(appearance: _lighthouse),
                  center: ResourceLabel(
                    title: _lighthouse.name,
                    detail: "Nobody has lit it since the storm",
                  ),
                ),
              ),
            ),
      ],
    ),
  ),
);

final _lighthouse = appearanceCalled(
  label: "The old lighthouse on the rocks",
  accent: const Color(0xff2e9e83).toSkirColor(),
  icon: skir.Icon.wrapIconify("material-symbols:shield"),
  kind: "Message",
);

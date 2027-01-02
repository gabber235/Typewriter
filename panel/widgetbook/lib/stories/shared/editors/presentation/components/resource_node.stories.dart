import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";
import "package:widgetbook_workspace/support/story_groups.dart";

/// The cards of a page. The outline says how the story goes on from one, and
/// what lies on it takes its size from the room there is.
@widgetbook.UseCase(
  name: "Cards and their icons",
  type: ResourceNode,
  path: "Building blocks/Colors and text",
)
Widget resourceNodeUseCase(BuildContext context) => Story(
  const [],
  at: PanelLocation.component(
    StoryGroups(
      width: 920,
      groups: [
        for (final flow in ResourceFlow.values)
          StoryGroup(
            switch (flow) {
              ResourceFlow.begins => "Where a story begins",
              ResourceFlow.goesOn => "Where it goes on",
              ResourceFlow.chooses => "Where it chooses what comes next",
            },
            [for (final kind in _kinds) _Card(kind: kind, flow: flow)],
          ),
        StoryGroup("The same card in every size", [
          for (final size in const [
            Size(50, 50),
            Size(200, 30),
            Size(200, 50),
            Size(250, 100),
            Size(250, 150),
          ])
            for (final flow in [ResourceFlow.goesOn, ResourceFlow.chooses])
              _Ground(size: size, flow: flow),
        ]),
        StoryGroup("An icon by its name, one an extension drew, and none", [
          for (final icon in [
            skir.Icon.wrapIconify("material-symbols:book"),
            skir.Icon.wrapSvg(_drawn),
            null,
          ])
            for (final size in const [18.0, 32.0, 56.0])
              _Framed(
                child: ResourceIcon(
                  icon: icon,
                  size: size,
                  color: const Color(0xff3f51b5),
                ),
              ),
        ]),
      ],
    ),
  ),
);

const _drawn =
    "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 24 24\"> "
    "<path d=\"M4 4h16v16H4z\" fill=\"currentColor\"/></svg>";

const _kinds = [
  ("Join event", "material-symbols:door-open", 0xffc98a1b),
  ("Message", "material-symbols:mail", 0xff5e7ce2),
  ("Gate", "material-symbols:shield", 0xff2e9e83),
  // No icon has this name, so its letter stands in for it.
  ("Unknown", "missing:there-is-no-such-icon", 0xffb0508a),
];

class _Card extends StatelessWidget {
  const _Card({required this.kind, required this.flow});

  final (String, String, int) kind;
  final ResourceFlow flow;

  @override
  Widget build(BuildContext context) {
    final (name, icon, color) = kind;
    return SizedBox(
      width: 200,
      height: 50,
      child: ResourceNode(
        appearance: appearanceCalled(
          label: name,
          accent: Color(color).toSkirColor(),
          icon: skir.Icon.wrapIconify(icon),
          kind: name,
        ),
        summary: "What it does",
        flow: flow,
      ),
    );
  }
}

class _Ground extends StatelessWidget {
  const _Ground({required this.size, required this.flow});

  final Size size;
  final ResourceFlow flow;

  static final _lighthouse = appearanceCalled(
    label: "The old lighthouse on the rocks",
    accent: const Color(0xff2e9e83).toSkirColor(),
    icon: skir.Icon.wrapIconify("material-symbols:shield"),
    kind: "Message",
  );

  @override
  Widget build(BuildContext context) => SizedBox.fromSize(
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
  );
}

/// Shows the room [child] keeps, also while it is empty.
class _Framed extends StatelessWidget {
  const _Framed({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      border: Border.all(color: context.colors.borderSubtle),
    ),
    child: child,
  );
}

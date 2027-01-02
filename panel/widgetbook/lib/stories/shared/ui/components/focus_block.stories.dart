import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";
import "package:widgetbook_workspace/support/story_groups.dart";

/// How a person sees where the keyboard is.
///
/// A ring finds the shape of whatever it is around by itself. What holds more
/// things is passed as one: Enter goes in, Escape comes back out, and the glow
/// shows how deep you are.
@widgetbook.UseCase(
  name: "Where the keyboard is",
  type: FocusArea,
  path: "Around every page/Keyboard",
)
Widget focusUseCase(BuildContext context) => Story(
  const [],
  at: PanelLocation.component(
    StoryGroups(
      width: 980,
      groups: [
        StoryGroup("A ring around any shape", [
          for (final shape in _shapes)
            _Spot(
              child: ShapeRing(shown: true, child: Center(child: shape)),
            ),
        ]),
        StoryGroup("What stays behind of a thing that is picked up", [
          for (final shape in _shapes)
            _Spot(
              child: ShapeLeftBehind(gone: true, child: Center(child: shape)),
            ),
        ]),
        const StoryGroup("Going into a map to move its pin", [
          _Map(name: "Start", color: Colors.green),
          _Map(name: "Finish", color: Colors.orange),
        ]),
        const StoryGroup("Going into a building, a floor and a room", [
          _Building(name: "Lighthouse"),
          _Building(name: "Harbor inn"),
        ]),
      ],
    ),
  ),
);

class _Spot extends StatelessWidget {
  const _Spot({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 140,
    child: FittedBox(child: SizedBox.square(dimension: 170, child: child)),
  );
}

final _shapes = [
  const _Block(width: 110, height: 140, corners: 12),
  Transform.rotate(
    angle: 0.2,
    child: const _Block(width: 110, height: 110, corners: 4),
  ),
  Transform(
    alignment: Alignment.centerLeft,
    transform: Matrix4.identity()
      ..setEntry(3, 2, 0.004)
      ..rotateY(0.7),
    child: const _Block(width: 130, height: 130, corners: 12),
  ),
  const _Block(width: 120, height: 120, corners: 60),
  const Stack(
    alignment: Alignment.center,
    clipBehavior: Clip.none,
    children: [
      _Block(width: 150, height: 60, corners: 30),
      _Block(width: 60, height: 150, corners: 8),
    ],
  ),
  const Text("Only words"),
];

class _Block extends StatelessWidget {
  const _Block({
    required this.width,
    required this.height,
    required this.corners,
  });

  final double width;
  final double height;
  final double corners;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: context.colors.contentBrand,
      borderRadius: BorderRadius.circular(corners),
    ),
    child: SizedBox(width: width, height: height),
  );
}

class _Map extends HookWidget {
  const _Map({required this.name, required this.color});

  final String name;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final pin = useState(Alignment.center);
    return Column(
      spacing: 8,
      children: [
        Text(name),
        FocusBlock(
          onMove: (direction) {
            final by = HeldCommands.biggerSteps.isHeld ? 0.5 : 0.1;
            final (x, y) = switch (direction) {
              TraversalDirection.left => (-by, 0.0),
              TraversalDirection.right => (by, 0.0),
              TraversalDirection.up => (0.0, -by),
              TraversalDirection.down => (0.0, by),
            };
            pin.value = Alignment(
              (pin.value.x + x).clamp(-1, 1),
              (pin.value.y + y).clamp(-1, 1),
            );
          },
          builder: (context, focus, enter) => GestureDetector(
            onTap: enter,
            child: Well(
              open: focus == BlockFocus.inside,
              child: SizedBox(
                width: 180,
                height: 120,
                child: AnimatedAlign(
                  alignment: pin.value,
                  duration: const Duration(milliseconds: 90),
                  child: Icon(Icons.place_rounded, color: color),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Building extends StatelessWidget {
  const _Building({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) => _Place(
    name: name,
    children: [
      for (final floor in ["Upstairs", "Downstairs"])
        _Place(
          name: floor,
          children: [
            for (final room in ["Left room", "Right room"])
              _Place(name: room, children: const [_Lamp(), _Lamp()]),
          ],
        ),
    ],
  );
}

class _Place extends StatelessWidget {
  const _Place({required this.name, required this.children});

  final String name;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => FocusArea(
    child: Surface(
      color: Color.alphaBlend(
        context.colors.contentPrimary.withValues(alpha: 0.05),
        Surface.colorOf(context),
      ),
      child: Builder(
        builder: (context) => DecoratedBox(
          decoration: BoxDecoration(
            color: Surface.colorOf(context),
            borderRadius: const BorderRadius.all(Radius.circular(10)),
          ),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 10,
              children: [
                Text(name, maxLines: 1),
                Wrap(spacing: 14, runSpacing: 14, children: children),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _Lamp extends HookWidget {
  const _Lamp();

  @override
  Widget build(BuildContext context) {
    final on = useState(false);
    return Button.icon(
      label: on.value ? "Turn off" : "Turn on",
      icon: Icon(on.value ? Icons.lightbulb : Icons.lightbulb_outline),
      size: ButtonSize.small,
      selected: on.value,
      color: on.value ? context.colors.warning : null,
      onPressed: () => on.value = !on.value,
    );
  }
}

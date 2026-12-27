import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";

/// Two places on a small map. The keyboard passes a map as one thing, and Enter
/// goes in to move its pin. Escape comes back out.
@widgetbook.UseCase(
  name: "Focus block",
  type: FocusBlock,
  path: "Around every page/Keyboard",
)
Widget focusBlockUseCase(BuildContext context) => Story(
  const [],
  at: PanelLocation.component(
    Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 20,
      children: [
        Button(label: "Swap places", autofocus: true, onPressed: () {}),
        const Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 24,
          children: [
            _Map(name: "Start", color: Colors.green),
            _Map(name: "Finish", color: Colors.orange),
          ],
        ),
        Button(label: "Save the route", onPressed: () {}),
      ],
    ),
  ),
);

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

/// A building with floors, floors with rooms, and rooms with things in them.
/// Enter goes one deeper and Escape one back, and the glow shows how deep you
/// are.
@widgetbook.UseCase(
  name: "Focus areas inside each other",
  type: FocusArea,
  path: "Around every page/Keyboard",
)
Widget focusAreaUseCase(BuildContext context) => Story(
  const [],
  at: PanelLocation.component(
    SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: SizedBox(
        width: 620,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 20,
          children: [
            Button(label: "New building", autofocus: true, onPressed: () {}),
            for (final building in ["Lighthouse", "Harbor inn"])
              _Place(
                name: building,
                children: [
                  for (final floor in ["Upstairs", "Downstairs"])
                    Expanded(
                      child: _Place(
                        name: floor,
                        children: [
                          for (final room in ["Left room", "Right room"])
                            Expanded(
                              child: _Place(
                                name: room,
                                children: const [_Lamp(), _Lamp()],
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    ),
  ),
);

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
                Row(spacing: 14, children: children),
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

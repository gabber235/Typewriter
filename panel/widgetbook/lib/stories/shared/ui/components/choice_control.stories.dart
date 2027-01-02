import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";

const _engines = <({String name, IconData icon, Color color})>[
  (name: "Paper", icon: Icons.description_outlined, color: Color(0xFFE5534B)),
  (name: "Fabric", icon: Icons.grid_on, color: Color(0xFFE0B354)),
  (name: "Minestom", icon: Icons.bolt, color: Color(0xFF3FA7F0)),
  (name: "Velocity", icon: Icons.speed, color: Color(0xFF2BC4B0)),
  (name: "Folia", icon: Icons.eco_outlined, color: Color(0xFF5DBB63)),
  (name: "Sponge", icon: Icons.bubble_chart_outlined, color: Color(0xFFF2C230)),
];

/// One question that always takes the smallest control that can hold its
/// answers. With one engine there is nothing to choose, so nothing shows. Two
/// or three stand side by side. More of them, or a narrow place, make it a
/// dropdown. A choice can have an icon and a color of its own, which the four
/// looks compare.
@widgetbook.UseCase(
  name: "Choice control",
  type: ChoiceControl,
  path: "Building blocks/Buttons and choices",
)
Widget choiceControlUseCase(BuildContext context) {
  final count = context.knobs.int.slider(
    label: "Choices",
    initialValue: 3,
    min: 1,
    max: _engines.length,
  );
  final width = context.knobs.double.slider(
    label: "Width",
    initialValue: 420,
    min: 120,
    max: 600,
  );
  final unavailable = context.knobs.boolean(label: "Last one unavailable");
  final enabled = context.knobs.boolean(label: "Enabled", initialValue: true);
  return Story(
    const [],
    at: PanelLocation.component(
      SizedBox(
        width: width,
        child: HookBuilder(
          builder: (context) {
            final selected = useState<String?>(_engines.first.name);
            Widget look(
              String title, {
              bool icons = false,
              bool colors = false,
            }) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 6,
              children: [
                Text(title),
                ChoiceControl<String>(
                  semanticLabel: title,
                  enabled: enabled,
                  selected: selected.value,
                  choices: [
                    for (final (index, engine) in _engines.take(count).indexed)
                      Choice(
                        value: engine.name,
                        label: engine.name,
                        icon: icons ? Icon(engine.icon) : null,
                        color: colors ? engine.color : null,
                        enabled: !unavailable || index < count - 1,
                        note: unavailable && index == count - 1
                            ? "Not supported by this version"
                            : null,
                      ),
                  ],
                  onSelected: (engine) => selected.value = engine,
                ),
              ],
            );
            if (count == 1) {
              return const Text(
                "Only Paper can be used, so there is no control.",
              );
            }
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 20,
              children: [
                look("Plain"),
                look("With icons", icons: true),
                look("With colors", colors: true),
                look("With icons and colors", icons: true, colors: true),
              ],
            );
          },
        ),
      ),
    ),
  );
}

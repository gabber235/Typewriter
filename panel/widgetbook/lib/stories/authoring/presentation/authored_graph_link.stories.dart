import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";

/// Links between the same two entries, each with its own handle: the first one
/// as the knobs say, the others plain.
@widgetbook.UseCase(
  name: "Links between two entries",
  type: GraphLinkHandle,
  path: "Library and pages/Page canvas",
)
Widget graphLinkHandleStory(BuildContext context) {
  final count = context.knobs.int.slider(
    label: "Links",
    initialValue: 2,
    min: 1,
    max: 4,
  );
  final conditional = context.knobs.boolean(
    label: "Has a condition",
    initialValue: true,
  );
  final selected = context.knobs.boolean(label: "Selected");
  final focused = context.knobs.boolean(label: "Focused");
  final hovered = context.knobs.boolean(label: "Hovered");
  GraphElement entry(String name, int x) => GraphElement(
    id: GraphIdentifier(name),
    x: x,
    y: 0,
    width: 3,
    height: 2,
    builder: (context) => Card(child: Center(child: Text(name))),
  );
  return Story(
    const [],
    at: PanelLocation.component(
      SizedBox(
        width: 700,
        height: 300,
        child: Graph(
          data: GraphData(
            cellSize: 50,
            elements: [entry("Smith", 0), entry("Buy sword", 7)],
            edges: [
              for (var index = 0; index < count; index++)
                GraphEdge(
                  id: "link:$index",
                  source: const GraphIdentifier("Smith"),
                  target: const GraphIdentifier("Buy sword"),
                  color: Colors.blueGrey,
                  handle: (context) => GraphLinkHandle(
                    label:
                        "Link from Smith to Buy sword, ${index + 1} of $count",
                    conditional: index == 0 && conditional,
                    selected: index == 0 && selected,
                    focused: index == 0 && focused,
                    hovered: index == 0 && hovered,
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

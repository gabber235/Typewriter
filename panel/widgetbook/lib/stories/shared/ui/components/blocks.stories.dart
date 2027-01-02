import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";

/// Things that belong together lie on a block, and a block inside another one
/// stands out from it again. Steps that follow each other are joined by a line.
/// A step that has nothing to show takes no room, and the line goes past it.
@widgetbook.UseCase(
  name: "Blocks in steps",
  type: Block,
  path: "Inspector/Layout and text",
)
Widget blocksUseCase(BuildContext context) {
  final depth = context.knobs.int.slider(
    label: "Blocks inside each other",
    initialValue: 2,
    min: 1,
    max: 4,
  );
  final joined = context.knobs.boolean(label: "Joined", initialValue: true);
  final changes = context.knobs.boolean(
    label: "Changes something",
    initialValue: true,
  );
  return Story(
    const [],
    at: PanelLocation.component(
      SizedBox(
        width: 376,
        child: StepColumn(
          gap: 14,
          joined: joined,
          children: [
            const Block(child: Text("Runs always")),
            _Nested(depth: depth),
            Block(
              child: changes
                  ? const Text("Adds 10 coins")
                  : const SizedBox.shrink(),
            ),
            const Block(child: Text("Then says goodbye")),
          ],
        ),
      ),
    ),
  );
}

class _Nested extends StatelessWidget {
  const _Nested({required this.depth, this.at = 0});

  static const _words = [
    "Drops an item",
    "A potion",
    "Night vision",
    "For 3 minutes",
  ];

  final int depth;
  final int at;

  @override
  Widget build(BuildContext context) => Block(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: context.spacing.space3,
      children: [
        Text(_words[at]),
        if (at + 1 < depth) _Nested(depth: depth, at: at + 1),
      ],
    ),
  );
}

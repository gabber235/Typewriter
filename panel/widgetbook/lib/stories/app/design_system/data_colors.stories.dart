import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";
import "package:widgetbook_workspace/support/story_groups.dart";

/// The colors people give a Book, a Tag or a Page. Text stays readable on each
/// of them, and in each of them on a soft tint of the same color.
@widgetbook.UseCase(
  name: "Colors of Books, Tags and Pages",
  type: Surface,
  path: "Building blocks/Colors and text",
)
Widget dataColorsUseCase(BuildContext context) => Story(
  const [],
  at: PanelLocation.component(
    StoryGroups(
      groups: [
        StoryGroup("Filled with the color", [
          for (final (index, color) in sampleColors.indexed)
            _Tile(
              name: "Color ${index + 1}",
              fill: (_) => color,
              ink: (context, _) => color.on(context),
            ),
        ]),
        StoryGroup("The same colors, softer", [
          for (final (index, color) in sampleColors.indexed)
            _Tile(
              name: "Color ${index + 1}",
              fill: (context) => Color.alphaBlend(
                color.withValues(alpha: context.isDarkMode ? 0.19 : 0.12),
                Surface.colorOf(context),
              ),
              ink: (_, fill) => color.readableOn(fill, contrast: 5.1),
            ),
        ]),
      ],
    ),
  ),
);

class _Tile extends StatelessWidget {
  const _Tile({required this.name, required this.fill, required this.ink});

  final String name;
  final Color Function(BuildContext context) fill;
  final Color Function(BuildContext context, Color fill) ink;

  @override
  Widget build(BuildContext context) {
    final color = fill(context);
    final foreground = ink(context, color);
    return ClipRRect(
      borderRadius: context.shapes.largeBorderRadius,
      child: ColoredBox(
        color: color,
        child: Surface(
          color: color,
          foreground: foreground,
          child: SizedBox(
            width: 150,
            child: Padding(
              padding: EdgeInsets.all(context.spacing.space4),
              child: Row(
                spacing: context.spacing.space2,
                children: [
                  const Icon(Icons.label_rounded, size: 20),
                  Flexible(
                    child: Builder(
                      builder: (context) => Text(
                        name,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(color: Surface.foregroundOf(context)),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

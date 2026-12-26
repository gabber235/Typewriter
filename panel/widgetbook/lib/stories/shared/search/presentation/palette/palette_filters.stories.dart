import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";

/// The filters under the query of the palette. At most eight show, fewer when
/// they do not fit, and the rest are behind More.
@widgetbook.UseCase(
  name: "Search filters",
  type: PaletteFilters,
  path: "Search/Search window",
)
Widget paletteFiltersUseCase(BuildContext context) {
  final generator = Generator(context.knobs.seed());
  final count = context.knobs.int.slider(
    label: "Filters",
    initialValue: 12,
    min: 1,
    max: 20,
  );
  final filters = [
    for (final word
        in generator.list(count, (generator) => generator.word()).toSet())
      KeyValueSelectorDefinition(id: word, key: "$word:"),
  ];
  final filling = context.knobs.boolean(label: "Filling in the first");
  return Story(
    [
      ...context.knobs.traits("Window", {
        "Desktop": const [],
        "Phone": [window(const Size(390, 780))],
      }),
    ],
    at: PanelLocation.component(
      Align(
        alignment: Alignment.topCenter,
        child: PaletteFilters(
          filters: filters,
          open: filling ? filters.first.id : null,
          onFilter: (_) {},
          onMore: () {},
        ),
      ),
    ),
  );
}

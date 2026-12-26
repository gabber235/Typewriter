import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/press.dart";
import "package:widgetbook_workspace/support/story.dart";

/// The query field on its own, with what it suggests for the text in it.
@widgetbook.UseCase(
  name: "Search bar",
  type: QueryBar,
  path: "Search/Search window",
)
Widget queryBarDefaultUseCase(BuildContext context) {
  final initial = context.knobs.object.dropdown(
    label: "Query",
    options: const ["type:book #quest village", "type:", ""],
    labelBuilder: (query) => switch (query) {
      "" => "Empty",
      "type:" => "A filter without its value",
      _ => "Filters and a word",
    },
    initialOption: "type:book #quest village",
  );
  final width = context.knobs.double.slider(
    label: "Width",
    initialValue: 520,
    min: 240,
    max: 900,
  );
  return Story(
    const [],
    presses: context.knobs.startsOpen([Press.first<QueryBar>()]),
    at: PanelLocation.component(
      SizedBox(
        width: width,
        child: _QueryBarStory(key: ValueKey(initial), initial: initial),
      ),
    ),
  );
}

/// A query bar that keeps what the user types, starting from [initial].
class _QueryBarStory extends HookWidget {
  const _QueryBarStory({required this.initial, super.key});

  final String initial;

  @override
  Widget build(BuildContext context) {
    final query = useState(initial);
    return QueryBar(
      query: query.value,
      selectors: mockQuerySelectors,
      onQueryChanged: (next) => query.value = next,
    );
  }
}

import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";
import "package:widgetbook_workspace/support/story_groups.dart";

/// One result in each state it can have, with the actions a person reaches from
/// it, and as it stands outside of the search window. Less room and larger text
/// take away what matters least first.
@widgetbook.UseCase(
  name: "A result in every state",
  type: SearchResultRow,
  path: "Search/Search window",
)
Widget searchResultRowUseCase(BuildContext context) {
  final width = context.knobs.double.slider(
    label: "Width",
    initialValue: 860,
    min: 240,
    max: 860,
  );
  final scale = context.knobs.double.slider(
    label: "Text scale",
    initialValue: 1,
    min: 1,
    max: 2,
  );
  return Story(
    const [],
    at: PanelLocation.component(
      Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: StoryGroups(
            width: width + 2 * context.spacing.space6,
            groups: [
              const StoryGroup("Waiting, and where the keyboard is", [
                _InPalette(actions: 2, child: _Mayor()),
                _InPalette(actions: 2, child: _Mayor(focused: true)),
              ], stacked: true),
              const StoryGroup("With one other action, and with none", [
                _InPalette(actions: 1, child: _Mayor(focused: true)),
                _InPalette(actions: 0, child: _Mayor(focused: true)),
              ], stacked: true),
              const StoryGroup("Chosen, opening, and not to be opened", [
                _InPalette(actions: 2, child: _Mayor(selected: true)),
                _InPalette(actions: 2, child: _Mayor(loading: true)),
                _InPalette(actions: 2, child: _Mayor(enabled: false)),
              ], stacked: true),
              const StoryGroup("With nothing more to say", [
                _InPalette(actions: 2, child: _Mayor(details: false)),
              ], stacked: true),
              StoryGroup("Outside of the search window", [
                for (final density in SearchResultDensity.values)
                  if (density != SearchResultDensity.row)
                    _Mayor(density: density),
              ], stacked: true),
            ],
          ),
        ),
      ),
    ),
  );
}

class _Mayor extends StatelessWidget {
  const _Mayor({
    this.density = SearchResultDensity.row,
    this.selected = false,
    this.focused = false,
    this.loading = false,
    this.enabled = true,
    this.details = true,
  });

  final SearchResultDensity density;
  final bool selected;
  final bool focused;
  final bool loading;
  final bool enabled;
  final bool details;

  static const _result = SearchResult(
    id: "shell.story",
    type: SearchResultType(
      id: "story",
      rowRendererId: "story.row",
      label: "Story",
    ),
    payload: "story",
    title: "Meet the Mayor",
  );

  @override
  Widget build(BuildContext context) => SearchResultRow(
    row: SearchResultRowContext(
      result: _result,
      selected: selected,
      focused: focused,
      loading: loading,
      onTap: enabled ? () {} : null,
      shortcutActivator: const SingleActivator(LogicalKeyboardKey.enter),
    ),
    density: density,
    accent: Colors.purple,
    leading: const Icon(Icons.article_outlined),
    kindLabel: "page",
    title: "Meet the Mayor",
    body: details
        ? const SearchResultDescription(description: "Main Quest. Village")
        : null,
  );
}

/// Gives a row of the palette what opening it does and its other actions.
class _InPalette extends StatelessWidget {
  const _InPalette({required this.actions, required this.child});

  static const _names = ["Move to page", "Copy name"];

  final int actions;
  final Widget child;

  @override
  Widget build(BuildContext context) => SearchResultControls(
    verb: "Open",
    actions: [
      for (final name in _names.take(actions))
        SearchResultControl(label: name, onPressed: () {}),
    ],
    onMore: actions == 0 ? null : () {},
    child: child,
  );
}

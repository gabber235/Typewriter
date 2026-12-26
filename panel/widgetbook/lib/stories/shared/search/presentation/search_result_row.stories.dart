import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";

/// The uniform host chrome: the surface picks the density, the resource's
/// appearance supplies the title, accent and icon, and the presentation adds
/// optional details below the title.
@widgetbook.UseCase(
  name: "Result row",
  type: SearchResultRow,
  path: "Search/Results",
)
Widget searchResultRowUseCase(BuildContext context) {
  final density = context.knobs.object.dropdown(
    label: "Density",
    options: SearchResultDensity.values,
    labelBuilder: (density) => density.name,
    initialOption: SearchResultDensity.row,
  );
  final details = context.knobs.boolean(label: "Details", initialValue: true);
  final enabled = context.knobs.boolean(label: "Enabled", initialValue: true);
  final selected = context.knobs.boolean(label: "Selected");
  final focused = context.knobs.boolean(label: "Focused", initialValue: true);
  final loading = context.knobs.boolean(label: "Loading");
  final actions = context.knobs.int.slider(
    label: "Other actions in the palette",
    initialValue: 2,
    min: 0,
    max: 4,
  );
  final width = context.knobs.double.slider(
    label: "Width",
    initialValue: 360,
    min: 240,
    max: 760,
  );
  final scale = context.knobs.double.slider(
    label: "Text scale",
    initialValue: 1,
    min: 1,
    max: 2,
  );
  const result = SearchResult(
    id: "shell.story",
    type: SearchResultType(
      id: "story",
      rowRendererId: "story.row",
      label: "Story",
    ),
    payload: "story",
    title: "Meet the Mayor",
  );
  return Story(
    const [],
    at: PanelLocation.component(
      Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: Center(
            child: SizedBox(
              width: width,
              child: _InPalette(
                when: density == SearchResultDensity.row,
                actions: actions,
                child: SearchResultRow(
                  row: SearchResultRowContext(
                    result: result,
                    selected: selected,
                    focused: focused,
                    loading: loading,
                    onTap: enabled ? () {} : null,
                    shortcutActivator: const SingleActivator(
                      LogicalKeyboardKey.enter,
                    ),
                  ),
                  density: density,
                  accent: Colors.purple,
                  leading: const Icon(Icons.article_outlined),
                  kindLabel: "page",
                  title: "Meet the Mayor",
                  body: details
                      ? const SearchResultDescription(
                          description: "Main Quest. Village",
                        )
                      : null,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Gives a row of the palette what opening it does and its other actions.
class _InPalette extends StatelessWidget {
  const _InPalette({
    required this.when,
    required this.actions,
    required this.child,
  });

  static const _names = ["Rename", "Move", "Duplicate", "Delete"];

  final bool when;
  final int actions;
  final Widget child;

  @override
  Widget build(BuildContext context) => !when
      ? child
      : SearchResultControls(
          verb: "Open",
          actions: [
            for (final name in _names.take(actions))
              SearchResultControl(label: name, onPressed: () {}),
          ],
          onMore: actions == 0 ? null : () {},
          child: child,
        );
}

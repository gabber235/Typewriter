import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";

/// The filters under the query of the palette: every kind of place in a Realm,
/// then the type. The ones that do not fit are behind More.
@widgetbook.UseCase(
  name: "Search filters",
  type: PaletteFilters,
  path: "Search/Search window",
)
Widget paletteFiltersUseCase(BuildContext context) {
  final room = context.knobs.double.slider(
    label: "Room",
    initialValue: 880,
    min: 200,
    max: 880,
  );
  final used = context.knobs.boolean(label: "A book is chosen");
  final filling = context.knobs.boolean(label: "Choosing a type");
  return Story(
    const [],
    at: PanelLocation.component(
      Align(
        alignment: Alignment.topCenter,
        child: SizedBox(
          width: room,
          child: PaletteFilters(
            filters: _filters,
            used: {if (used) "book"},
            open: filling ? authoringTypeSelectorId : null,
            onFilter: (_) {},
            onMore: () {},
          ),
        ),
      ),
    ),
  );
}

/// What a Realm with cinematics offers.
final _filters = [
  for (final (name, icon) in const [
    ("Book", "material-symbols:book"),
    ("Page", "material-symbols:description"),
    ("Track", "material-symbols:view-timeline-outline"),
    ("Cue", "material-symbols:theaters-outline"),
  ])
    KeyValueSelectorDefinition(
      id: name.toLowerCase(),
      key: "${name.toLowerCase()}:",
      icon: IconValue.iconify(icon),
    ),
  authoringTypeSelector,
];

import "package:typewriter_panel/typewriter_panel.dart";

Widget buildAuthoringCreationSearchResultItem(SearchResultRowContext row) {
  final option = row.result.payload as AuthoringCreationOption;
  final display = option.display;
  final icon = display?.icon;
  final description = option.disabledReason ?? display?.description.trim();
  return SearchResultRow(
    row: row,
    density: SearchResultDensity.row,
    accent: display?.searchResultAccent,
    leading: icon?.iconValue == null
        ? const Icon(Icons.add)
        : ResourceIcon(icon: icon),
    kindLabel: option.kind,
    title: option.label,
    available: option.disabledReason == null,
    footer: description == null || description.isEmpty
        ? null
        : SearchResultDescription(description: description),
  );
}

Widget buildSaveSearchResultItem(SearchResultRowContext row) => SearchResultRow(
  row: row,
  density: SearchResultDensity.row,
  leading: const Icon(Icons.bookmark_add_outlined),
  kindLabel: savedSearchSelector.label,
  title: saveSearchResultType.label!,
  footer: SearchResultDescription(
    description:
        'As "${(row.result.payload as SavableSearch).name}". '
        "It also finds what matches later",
  ),
);

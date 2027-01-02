import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_workspace/main.directories.g.dart";

/// The folders of the catalog in the order a person walks through them: first
/// the parts used everywhere, then each place of the panel.
///
/// A story names its folder as `path`, such as `Building blocks/Fields`.
const catalogFolders = {
  "Building blocks": [
    "Colors and text",
    "Buttons and choices",
    "Fields",
    "Tooltips and menus",
    "Messages",
    "Loading and motion",
  ],
  "Around every page": ["App bar and sidebar", "Keyboard"],
  "Search": ["Search window", "Pickers"],
  "Inspector": [
    "Whole inspector",
    "Actions",
    "Problems and conflicts",
    "Fields",
    "Links and uses",
    "Layout and text",
  ],
  "Library and pages": ["Realm", "Page", "X-ray"],
  "Organization": ["Organizations", "People", "Services"],
  "Signing in": ["Sign in and connect"],
};

/// The stories in their [catalogFolders].
///
/// Widgetbook would label every story with the class of its widget and hide
/// the name of the story, so the class level is left out here. The inner
/// folders start closed, so the tree opens as a short list.
final List<WidgetbookNode> catalog = [
  for (final MapEntry(key: area, value: folders) in catalogFolders.entries)
    WidgetbookFolder(
      name: area,
      children: [
        for (final folder in folders)
          WidgetbookFolder(
            name: folder,
            isInitiallyExpanded: false,
            children: _storiesIn(area, folder),
          ),
      ],
    ),
];

List<WidgetbookUseCase> _storiesIn(String area, String folder) => [
  for (final root in directories)
    if (root.name == area)
      for (final inner in root.children!)
        if (inner.name == folder)
          ...inner.leaves.whereType<WidgetbookUseCase>(),
]..sort((a, b) => a.name.compareTo(b.name));

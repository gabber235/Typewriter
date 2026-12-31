import "dart:io";

import "package:flutter_test/flutter_test.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_workspace/main.directories.g.dart";
import "package:widgetbook_workspace/support/catalog.dart";

import "support/story_parts.dart";

/// What holds for the catalog as a whole. `stories/` renders the stories.
void main() {
  // Widgetbook opens a story by its path, so it cannot show the second of two
  // stories with the same name in one folder.
  test("every story has its own place in the catalog", () {
    expect(stories, hasLength(catalogStories.length));
    expect(
      {for (final story in catalogStories) story.name},
      {
        for (final story in WidgetbookRoot(
          children: directories,
        ).leaves.whereType<WidgetbookUseCase>())
          story.name,
      },
      reason: "a story outside catalogFolders is never shown",
    );
  });

  test("every folder of the catalog holds stories", () {
    for (final area in catalog) {
      for (final folder in area.children!) {
        expect(folder.children, isNotEmpty, reason: folder.path);
      }
    }
  });

  // A part without a file would leave its stories out, and nothing else in the
  // run would know.
  test("every part of the stories has its file", () {
    expect(
      {
        for (final file in Directory("test/stories").listSync().cast<File>())
          file.uri.pathSegments.last: file.readAsLinesSync().last,
      },
      {
        for (var part = 1; part <= storyParts; part++)
          "part_${part}_test.dart": "void main() => renderStories($part);",
      },
    );
  });
}

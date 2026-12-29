import "dart:io";

import "package:flutter_test/flutter_test.dart";

/// Where items that can be selected are made, and why Shift knows what lies
/// between two of them there.
const _selectors = {
  "features/members/presentation/people_row.dart": "PeoplePage orders them",
  "authoring/presentation/authored_resource_items.dart":
      "the lists, grids and trees of resources order them",
  "features/services/presentation/services_graph.dart": "a graph has no order",
  "authoring/presentation/authored_graph_link.dart": "a graph has no order",
  "shared/editors/presentation/timeline/presentation/timeline_cue.dart":
      "a timeline has no order",
};

const _glide = "shared/ui/components/glide_to_middle.dart";

/// What scrolls to something on its own way.
final _scrolls = RegExp(r"\bensureVisible\(|\bshowOnScreen\(");

/// What lets Flutter jump to what gets the keyboard.
final _jumps = RegExp(
  r"(Ordered|ReadingOrder|WidgetOrder)TraversalPolicy\(\)(?!\s*\.)"
  r"|FocusTraversalGroup\((?!\s*policy:)",
);

final _selector = RegExp(r"\bSelector\(\s*selectableId:");

void main() {
  final files = {
    for (final file in Directory("lib").listSync(recursive: true))
      if (file is File &&
          file.path.endsWith(".dart") &&
          !file.path.contains(RegExp(r"\.(g|freezed|gr)\.dart$")) &&
          !file.path.contains("/skirout/"))
        file.path.substring("lib/".length): file.readAsStringSync(),
  };

  List<String> having(RegExp what) => [
    for (final MapEntry(key: path, value: source) in files.entries)
      if (path != _glide && source.contains(what)) path,
  ];

  test("every list brings things into view in the same way", () {
    expect(
      having(_scrolls),
      isEmpty,
      reason:
          "FollowsFocus keeps the focus in the middle by itself. Call "
          "glideToMiddle for a mark that is not the focus.",
    );
  });

  test("nothing jumps to the focus before it can glide there", () {
    expect(
      having(_jumps),
      isEmpty,
      reason: "Give the traversal group a policy with FollowsFocus.onlyFocus.",
    );
  });

  test("every place with items to select has an order, or a reason to have "
      "none", () {
    expect(
      having(_selector).toSet(),
      _selectors.keys.toSet(),
      reason: "Put a SelectionOrder around a list, then name the place here.",
    );
  });
}

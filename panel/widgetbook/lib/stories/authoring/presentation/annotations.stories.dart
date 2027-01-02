import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/data/authoring/annotated_page.dart";
import "package:widgetbook_workspace/data/authoring/busy_page.dart";
import "package:widgetbook_workspace/stories/features/realms/presentation/realm_story.dart";
import "package:widgetbook_workspace/support/story.dart";

const _path = "Library and pages/Page";

const _blue = Color(0xff2196f3);
const _green = Color(0xff4caf50);
const _purple = Color(0xff9c27b0);
const _yellow = Color(0xffffc107);
const _orange = Color(0xffff9800);

Widget _story(AuthoringDocument content) => Story(
  [signedIn(ada, organization: acme), exampleRealm(content: content)],
  at: PanelLocation.route(
    const RealmRouteTree().surface(showcaseScope, content.open(arrivalPage)),
  ),
);

/// What people write and mark between the entries of a page. Drag an area by its
/// title and all that lies on it comes along. Press a note twice to write on
/// it. Select cards and press A for an area around them.
@widgetbook.UseCase(name: "Notes and areas", type: Graph, path: _path)
Widget notesAndAreasUseCase(BuildContext context) =>
    _story(switch (context.knobs.object.segmented(
      label: "Page",
      options: const [
        "Of an act",
        "With areas in areas",
        "With notes of every length",
      ],
      initialOption: "Of an act",
    )) {
      "With areas in areas" => _nested,
      "With notes of every length" => _notes,
      _ => ExampleRealm.document,
    });

final _nested = annotatedPage(const [
  Annotated.area("Everything before the storm", _blue, (-2, -3, 23, 12)),
  Annotated.area("The sea sets the mood", _green, (9, -1, 11, 7)),
  Annotated.area("", _purple, (27, -3, 7, 4)),
  Annotated.area("Room for the second act, once the keeper is found", _orange, (
    27,
    2,
    7,
    7,
  )),
], entries: true);

final _notes = annotatedPage(const [
  Annotated.note("Louder here?", _yellow, (0, 0, 5, 2)),
  Annotated.note("", _yellow, (6, 0, 5, 3)),
  Annotated.note(
    "## Before we open\n1. Walk the quay *without* the map\n"
    "2. Ask **two people** who never played\n"
    "3. Check the [weather table](https://example.com)",
    _green,
    (12, 0, 7, 5),
  ),
  Annotated.note(
    "### What we know about the keeper\n"
    "He came to the harbour as a boy and never left. The lamp was his "
    "father's work, and he talks about it as if it were family.\n\n"
    "He does not lie, but he leaves things out:\n"
    "- the boat that left the night before\n"
    "- the second key\n"
    "- who paid for the oil\n\n"
    "Every scene with him should let one of these slip.",
    _blue,
    (0, 4, 7, 4),
  ),
  Annotated.note(
    "> Mind the third plank\n\nKeep this line, people quote it.",
    _purple,
    (12, 6, 7, 4),
  ),
]);

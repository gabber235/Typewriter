import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/data/authoring/showcase.dart";
import "package:widgetbook_workspace/data/features/publication.dart";
import "package:widgetbook_workspace/support/press.dart";
import "package:widgetbook_workspace/support/story.dart";

import "realm_story.dart";

const _noRealm = "No realm open";

/// The large review, on a book of what a person looked for.
const _searched = "Large review, searched";

/// Where nothing asks for attention, so there is no button.
const _quiet = {
  _noRealm,
  "Everything published",
  "Nothing published yet",
  // It opens by itself, as the shortcut does before there is a button.
  "Still comparing",
};

/// What changed in a realm since the players got it. Press a change to see what
/// it was and what it is now, and publish to send it out: the button says so for
/// a moment and leaves, since it is only there while the changes ask for
/// something.
@widgetbook.UseCase(
  name: "Changes",
  type: RealmChangesButton,
  path: "Around every page/App bar and sidebar",
)
Widget realmChangesButtonUseCase(BuildContext context) {
  final review = context.knobs.object.dropdown(
    label: "Review",
    options: [...storyPublications.keys, _searched, _noRealm],
    initialOption: "Ready",
  );
  final asked = context.knobs.boolean(label: "Details open");
  final details = switch (review) {
    "Ready" => asked,
    // Two things are wrong with one page, which only shows once it is open.
    "Warnings" => true,
    _ => false,
  };
  final open = _quiet.contains(review)
      ? const <Press>[]
      : context.knobs.startsOpen([
          Press.first<RealmChangesButton>(),
          if (details) Press.on("Arrival"),
          // On a phone the search waits for a press of its own.
          if (review == _searched &&
              StoryWindow.of(context) != StoryWindow.phone)
            Press.typing("dawn"),
        ]);
  return Story(
    presses: open,
    [
      signedIn(ada, organization: acme),
      ...storyPublications[review == _searched ? "Large review" : review] ??
          [showcaseRealm()],
    ],
    at: PanelLocation.route(
      review == _noRealm
          ? OrganizationRoute(
              organizationId: acme.organizationId.id,
              children: const [ServicesRoute()],
            )
          : const RealmRouteTree().realm(showcaseScope),
    ),
  );
}

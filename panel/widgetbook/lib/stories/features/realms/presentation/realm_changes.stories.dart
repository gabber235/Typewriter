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

/// Where nothing asks for attention, so there is no button.
const _quiet = {_noRealm, "Everything published", "Nothing published yet"};

/// What changed in the showcase realm and publishing it. Publish, and the
/// button says so for a moment and leaves: it is only there while the changes
/// ask for something.
@widgetbook.UseCase(
  name: "Changes",
  type: RealmChangesButton,
  path: "Around every page/App bar",
)
Widget realmChangesButtonUseCase(BuildContext context) {
  final review = context.knobs.object.dropdown(
    label: "Review",
    options: [...storyPublications.keys, _noRealm],
    initialOption: "Ready",
  );
  final open = _quiet.contains(review)
      ? const <Press>[]
      : context.knobs.startsOpen([Press.first<RealmChangesButton>()]);
  return Story(
    presses: open,
    [
      signedIn(ada, organization: acme),
      showcaseRealm(),
      ...?storyPublications[review],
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

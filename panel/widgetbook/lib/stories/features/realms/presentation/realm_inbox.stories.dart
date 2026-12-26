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

/// The review of the showcase Realm, as the organization app bar shows it:
/// the inbox button opens it, and outside a Realm the activity button
/// shows the organization's own saves instead.
@widgetbook.UseCase(
  name: "Realm inbox",
  type: RealmInboxButton,
  path: "Around every page/App bar",
)
Widget realmInboxButtonUseCase(BuildContext context) {
  final review = context.knobs.object.dropdown(
    label: "Review",
    options: [...storyPublications.keys, _noRealm],
    initialOption: "Ready",
  );
  final open = review == _noRealm
      ? const <Press>[]
      : context.knobs.startsOpen([Press.first<RealmInboxButton>()]);
  final windows = context.knobs.traits("Window", {
    "Desktop": const [],
    "Compact": const [compact],
  });
  return Story(
    presses: open,
    [
      signedIn(ada, organization: acme),
      showcaseRealm(),
      ...?storyPublications[review],
      ...windows,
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

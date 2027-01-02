import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/data/authoring/showcase.dart";
import "package:widgetbook_workspace/data/features/organization.dart";
import "package:widgetbook_workspace/data/features/topology.dart";
import "package:widgetbook_workspace/stories/features/organizations/organization_page.dart";
import "package:widgetbook_workspace/support/press.dart";
import "package:widgetbook_workspace/support/story.dart";

/// When someone else renames a quest in the Realm that changes: late enough to
/// have looked at the results first.
const _changesAfter = Duration(seconds: 4);

/// Search as it grows out of the app bar.
///
/// In a Realm it finds what the Realm holds, what can be created and the places
/// to go. On a page of the organization it finds the other organizations, the
/// Realms in every state and the command that makes an organization.
@widgetbook.UseCase(
  name: "Search in the app bar",
  type: AppBarPalette,
  path: "Search/Search window",
)
Widget appBarPaletteUseCase(BuildContext context) {
  final place = context.knobs.object.dropdown(
    label: "In",
    options: _Place.values,
    labelBuilder: (place) => place.label,
  );
  final presses = context.knobs.startsOpen([
    Press.on("Search"),
    // Far below what is loaded, where the rows still have to arrive.
    if (place == _Place.slow) Press.scrolling<SearchTreeRowWidget>(6500),
  ]);
  if (place == _Place.organization) {
    final scenario = completeTopologyScenario();
    return Story(
      [
        signedIn(
          ada,
          organization: acme,
          others: storyOrganizations(
            Generator(context.knobs.seed()),
            4,
          ).skip(1).toList(),
        ),
        servicesService(
          services: scenario.services,
          topology: scenario.topology,
        ),
      ],
      presses: presses,
      at: PanelLocation.route(organizationPage(const ServicesRoute())),
    );
  }
  final generator = Generator(context.knobs.seed());
  List<Tag> tags(String kind, int count) => generator
      .list(count, (generator) => tag("${generator.title()} $kind"))
      .sortedBy((tag) => tag.name);
  final quests = tags("quest", place == _Place.changing ? 8 : 240);
  return Story([
    signedIn(ada, organization: acme, others: [organization("Globex")]),
    everyRealmOpens,
    if (place == _Place.realm)
      showcaseRealm()
    else
      realm(tags: [...quests, ...tags("place", 4)]),
    if (place == _Place.slow) latency(const Duration(milliseconds: 1500)),
    if (place == _Place.changing)
      remoteChange(
        (edit) => edit.set(
          authoredFieldLocation(quests.first.tagId, ["name"]),
          skir.DataValue.wrapStringValue("Zzyzx Road quest"),
        ),
        after: _changesAfter,
      ),
  ], presses: presses);
}

enum _Place {
  realm("A Realm"),
  large("A Realm with more than is loaded"),
  slow("A Realm where the rest arrives slowly"),
  changing("A Realm where the order changes"),
  organization("A page of the organization");

  const _Place(this.label);

  final String label;
}

import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:typewriter_testkit/typewriter_testkit.dart" as testkit;
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_workspace/data/authoring/showcase.dart";
import "package:widgetbook_workspace/support/press.dart";
import "package:widgetbook_workspace/support/story.dart";

/// Where the [showcaseRealm] lives: Acme's Realm `main`.
final showcaseScope = AuthoringScope(
  organizationId: acme.organizationId,
  realmId: skir.recordId("realm_instance:main"),
);

/// The windows a Realm story opens in.
enum StoryWindow {
  desktop("Desktop"),
  compact("Compact"),
  phone("Phone");

  const StoryWindow(this.label);

  final String label;

  List<Trait> get traits => switch (this) {
    desktop => const [],
    compact => const [testkit.compact],
    phone => [testkit.window(const Size(390, 780))],
  };
}

/// The showcase Realm opened at [target] as Ada sees it, with knobs for
/// how the Realm answers and the window, plus [traits] of the story. [presses]
/// tells what to press at the start in a window.
Widget realmStory(
  BuildContext context, {
  SurfaceTarget target = const SurfaceTarget.home(),
  List<Trait> traits = const [],
  List<Press> Function(StoryWindow window)? presses,
}) {
  final window = context.knobs.object.dropdown(
    label: "Window",
    options: StoryWindow.values,
    labelBuilder: (window) => window.label,
  );
  return Story(
    [
      signedIn(ada, organization: acme),
      showcaseRealm(),
      ...traits,
      ...context.knobs.traits("Realm", {
        "Online": const [],
        "Host offline": const [realmHostStopped],
        "Checking": [servicesService(topologyArrives: false)],
        "Unavailable": [
          servicesService(
            topologyArrives: false,
            failure: StateError("The topology could not be read"),
          ),
        ],
        "Content unreadable": [
          realmDocumentFails(StateError("The Realm did not answer")),
        ],
      }),
      ...window.traits,
    ],
    presses: presses?.call(window) ?? const [],
    at: PanelLocation.route(
      const RealmRouteTree().surface(showcaseScope, target),
    ),
  );
}

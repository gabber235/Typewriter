import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/data/authoring/catalog_reading.dart";
import "package:widgetbook_workspace/stories/features/realms/presentation/realm_story.dart";
import "package:widgetbook_workspace/support/explorer/catalog_explorer.dart";
import "package:widgetbook_workspace/support/explorer/catalog_loader.dart";
import "package:widgetbook_workspace/support/explorer/made_up_values.dart";
import "package:widgetbook_workspace/support/story.dart";

/// Everything the Realm, the engine and the extensions publish, in the real
/// panel. What Kotlin adds or changes is here after the catalog is generated.
@widgetbook.UseCase(
  name: "Everything published",
  type: CatalogExplorer,
  path: "Library and pages/Realm",
)
Widget catalogExplorerUseCase(BuildContext context) {
  final conformance = context.knobs.boolean(label: "Conformance extension");
  return CatalogLoader(
    reading: conformance ? CatalogReading.conformance : CatalogReading.shipped,
    builder: (published) => Story(
      [
        signedIn(ada, organization: acme),
        exampleRealm(
          content: published.document,
          definitions: conformance ? ExampleRealm.conformance : null,
        ),
        problemsLeaveOut(published.madeUp),
      ],
      at: PanelLocation.route(
        const RealmRouteTree().surface(
          showcaseScope,
          const SurfaceTarget.home(),
        ),
      ),
      around: (run) => CatalogExplorer(
        key: ObjectKey(run.world),
        run: run,
        published: published,
        scope: showcaseScope,
      ),
    ),
  );
}

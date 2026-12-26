import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/data/authoring/showcase.dart";
import "package:widgetbook_workspace/stories/features/realms/presentation/realm_story.dart";
import "package:widgetbook_workspace/support/press.dart";

/// The showcase Realm at its home, on one of its resources or on one that is
/// gone, with the sections, breadcrumbs and navigator around it. The open menu
/// is that of the first breadcrumb, or on a phone the navigator.
@widgetbook.UseCase(
  name: "Realm page",
  type: ResourceSurface,
  path: "Library and pages/Realm",
)
Widget resourceSurfaceUseCase(BuildContext context) {
  final shown = context.knobs.object.dropdown(
    label: "Shows",
    options: const [
      "Page",
      "Home",
      "Book",
      "Library",
      "Tags",
      "Removed elsewhere",
    ],
    initialOption: "Page",
  );
  final menuOpen = context.knobs.boolean(label: "Menu open");
  return realmStory(
    context,
    presses: (window) => [
      if (menuOpen)
        ...switch (window) {
          StoryWindow.desktop => [Press.first<ResourceCrumbSelector>()],
          StoryWindow.compact => const [],
          StoryWindow.phone => [Press.first<ResourceRailMenuButton>()],
        },
    ],
    target: switch (shown) {
      "Home" => const SurfaceTarget.home(),
      "Book" => SurfaceTarget.resource(routed: showcaseBook.bookId),
      "Library" => SurfaceTarget.resource(routed: libraryId),
      "Tags" => SurfaceTarget.resource(routed: taxonomyId),
      "Removed elsewhere" => SurfaceTarget.resource(
        routed: skir.ResourceId(value: "page:removed"),
      ),
      _ => SurfaceTarget.resource(routed: showcasePage.pageId),
    },
  );
}

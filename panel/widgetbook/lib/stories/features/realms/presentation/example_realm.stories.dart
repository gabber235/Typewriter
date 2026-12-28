import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/stories/features/realms/presentation/realm_story.dart";
import "package:widgetbook_workspace/support/story.dart";

/// The panel on the real definitions of the engine and its extensions, with the
/// content of [ExampleRealm]. What is opened shows as a click on it would: at its
/// own place or on the page that holds it, with the inspector beside it.
@widgetbook.UseCase(
  name: "Real definitions",
  type: ResourceSurface,
  path: "Library and pages/Realm",
)
Widget exampleRealmUseCase(BuildContext context) => _ExampleRealm(
  ExampleRealm.content,
  {for (final (name, resource) in ExampleRealm.named) name: resource},
).story(context);

/// The same definitions on a server a team has built for years. What can be
/// opened is what strains the panel most, since a list of a thousand names helps
/// nobody.
@widgetbook.UseCase(
  name: "Years of work",
  type: ResourceSurface,
  path: "Library and pages/Realm",
)
Widget largeExampleRealmUseCase(BuildContext context) {
  final content = ExampleRealm.large;
  final relations = content.document.relations;
  List<skir.ResourceId> fullest(Iterable<skir.ResourceId> ids) =>
      ids.sortedBy<num>((it) => -relations.ownedBy(it).length);
  final book = fullest(content.document.entries.keys)
      .firstWhere((it) => content.nameOf(it).startsWith("Book: "));
  final pages = fullest(relations.ownedBy(book)).take(3);
  String holding(skir.ResourceId id, String things) =>
      "${relations.ownedBy(id).length} $things";
  return _ExampleRealm(content, {
    "Book of ${holding(book, "pages")}": book,
    for (final page in pages) "Page of ${holding(page, "elements")}": page,
  }).story(context);
}

/// Work in which the Realm found problems, as it reports them: in the review at
/// the top, and at each field once its element is open.
@widgetbook.UseCase(
  name: "Work with problems",
  type: ResourceSurface,
  path: "Library and pages/Realm",
)
Widget troubledExampleRealmUseCase(BuildContext context) => _ExampleRealm(
  ExampleRealm.troubled,
  {for (final (name, resource) in ExampleRealm.troubled.named) name: resource},
).story(context);

/// Every type of value a creator can hold, each in a definition that starts it
/// as the Realm does, on a page for each letter.
@widgetbook.UseCase(
  name: "Every kind of value",
  type: ResourceSurface,
  path: "Library and pages/Realm",
)
Widget everyValueUseCase(BuildContext context) =>
    _ExampleRealm(ExampleRealm.values, {
      for (final (name, resource) in ExampleRealm.values.named)
        if (name.startsWith("Static: ")) name.substring(8): resource,
    }, home: false).story(context);

/// The types of the conformance extension, which use what no extension a server
/// gets uses yet, such as cues that hold keyframes.
@widgetbook.UseCase(
  name: "Conformance extension",
  type: ResourceSurface,
  path: "Library and pages/Realm",
)
Widget conformanceExampleRealmUseCase(BuildContext context) =>
    _ExampleRealm(ExampleRealm.conformance.content, {
      for (final (name, resource) in ExampleRealm.conformance.content.named)
        name: resource,
    }, definitions: ExampleRealm.conformance).story(context);

final class _ExampleRealm {
  const _ExampleRealm(
    this.content,
    this.places, {
    this.definitions,
    this.home = true,
  });

  final ExampleContent content;
  final Map<String, skir.ResourceId> places;
  final ExampleDefinitions? definitions;

  /// Whether the home of the Realm can be opened beside the [places].
  final bool home;

  Widget story(BuildContext context) {
    final shown = context.knobs.object.dropdown(
      label: "Opens",
      options: [if (home) "Realm home", ...places.keys],
    );
    final opened = places[shown];
    return Story(
      [
        signedIn(ada, organization: acme),
        exampleRealm(
          content: content.document,
          review: content.review,
          definitions: definitions,
        ),
        if (opened != null)
          selected([
            AuthoringResourceIdentifier.inScope(showcaseScope, opened),
          ]),
      ],
      at: PanelLocation.route(
        const RealmRouteTree().surface(
          showcaseScope,
          opened == null
              ? const SurfaceTarget.home()
              : content.document.open(opened),
        ),
      ),
    );
  }
}

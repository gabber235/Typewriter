import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/data/authoring/busy_page.dart";
import "package:widgetbook_workspace/stories/features/realms/presentation/realm_story.dart";
import "package:widgetbook_workspace/support/story.dart";

/// The panel on the real definitions of the engine and its extensions. What is
/// opened shows as a click on it would: at its own place or on the page that
/// holds it, with the inspector beside it. The other knob says how the Realm is
/// doing.
@widgetbook.UseCase(
  name: "Realm",
  type: ResourceSurface,
  path: "Library and pages/Realm",
)
Widget exampleRealmUseCase(BuildContext context) {
  final named = ExampleRealm.named;
  return _opened(
    context,
    ExampleRealm.document,
    {
      for (final (name, resource) in named) name: resource,
      "Something removed elsewhere": skir.ResourceId(value: "page:removed"),
    },
    initial: named.firstWhere((it) => it.$1.endsWith(_quay)).$1,
    traits: realmStates(context),
  );
}

const _quay = ": Arrival at the quay";

/// The Realm of a server that a team has built for years. What can be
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
  return _opened(context, content.document, {
    "Book of ${holding(book, "pages")}": book,
    for (final page in pages) "Page of ${holding(page, "elements")}": page,
  });
}

/// Work in which the Realm found problems. The review at the top lists them, the
/// cards of the page carry a badge near and far, and each field tells its own
/// once its element is open. Some cards of the same colors have nothing wrong,
/// and must not look as if.
@widgetbook.UseCase(
  name: "Work with problems",
  type: ResourceSurface,
  path: "Library and pages/Realm",
)
Widget troubledExampleRealmUseCase(BuildContext context) {
  final content = ExampleRealm.troubled;
  final fork = content.named.firstWhere(
    (it) => it.$1.endsWith(": The fork in the road"),
  );
  return _opened(
    context,
    _troubled ??= _amongSound(content.document, fork.$2),
    {for (final (name, resource) in content.named) name: resource},
    initial: fork.$1,
    review: content.review,
  );
}

AuthoringDocument? _troubled;

/// [document] with cards on [page] that have nothing wrong.
AuthoringDocument _amongSound(
  AuthoringDocument document,
  skir.ResourceId page,
) {
  final edit = AuthoringEdit.fromDocument(document);
  final sound = <skir.ResourceId>[];
  for (final (index, name) in const [
    "follows_the_coast",
    "crosses_the_bridge",
    "meets_the_ferryman",
    "waits_for_the_tide",
    "asks_for_the_way_back",
    "rests_at_the_inn",
  ].indexed) {
    final id = skir.ResourceId(value: "entry:sound_$index");
    edit
      ..create(id, blankOf(exampleResource(": calm_sea")))
      ..set(
        skir.ValueLocation(resource: id, path: editorRootPath.field("name")),
        skir.DataValue.wrapStringValue(name),
      )
      ..moveGraphPlacement(id, index % 3 * 5, index < 3 ? -2 : 2);
    sound.add(id);
  }
  edit.linkDropped(
    skir.ValueLocation(resource: page, path: editorRootPath.field("elements")),
    sound,
  );
  return edit.toDocument();
}

/// What the conformance extension brings that no extension a server gets uses
/// yet, such as cues that hold keyframes. The panel has nothing of its own for
/// these: the shape of a card, its price and the sign post all come from the
/// extension.
@widgetbook.UseCase(
  name: "What an extension adds",
  type: ResourceCardFrame,
  path: "Library and pages/Realm",
)
Widget conformanceExampleRealmUseCase(BuildContext context) {
  final content = ExampleRealm.conformance.content;
  return _opened(
    context,
    content.document,
    {for (final (name, resource) in content.named) name: resource},
    definitions: ExampleRealm.conformance,
    initial: content.named
        .firstWhere((it) => it.$1.endsWith(": Everything the extension adds"))
        .$1,
  );
}

/// The panel on [document] as the Realm holds it, opened at one of [places].
Widget _opened(
  BuildContext context,
  AuthoringDocument document,
  Map<String, skir.ResourceId> places, {
  String? initial,
  skir.PublicationView? review,
  ExampleDefinitions? definitions,
  List<Trait> traits = const [],
}) {
  const home = "Realm home";
  final opened =
      places[context.knobs.object.dropdown(
        label: "Opens",
        options: [home, ...places.keys],
        initialOption: initial,
      )];
  return Story(
    [
      signedIn(ada, organization: acme),
      exampleRealm(content: document, review: review, definitions: definitions),
      if (opened != null)
        selected([AuthoringResourceIdentifier.inScope(showcaseScope, opened)]),
      ...traits,
    ],
    at: PanelLocation.route(
      const RealmRouteTree().surface(
        showcaseScope,
        opened == null ? const SurfaceTarget.home() : document.open(opened),
      ),
    ),
  );
}

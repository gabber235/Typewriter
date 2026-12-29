import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/data/authoring/busy_page.dart";
import "package:widgetbook_workspace/stories/features/realms/presentation/realm_story.dart";
import "package:widgetbook_workspace/support/story.dart";
import "package:widgetbook_workspace/support/switchboard.dart";

final _content = busyPage(40);

/// Places that lie far apart: pages of several books, a tag, a configuration
/// and a section. The third is gone when a person left it to somebody else.
List<KeptPlace> _pins(String amount) {
  final all = [
    for (final name in const [
      ": Arrival at the quay",
      ": Quest",
      ": The lamp goes out",
      ": Harbour chat",
      ": The keeper's request",
      ": People of the harbour",
      ": Wallet",
      ": The drowned lighthouse",
      ": storm_warning",
    ])
      _keep(exampleResource(name)),
  ];
  return switch (amount) {
    "None" => const [],
    "One" => all.take(1).toList(),
    "Nine" => all,
    "One was deleted" => [
      ...all.take(2),
      KeptPlace(
        place: RealmPlace(open: skir.ResourceId(value: "page:gone")),
        name: "The old harbour",
      ),
      all[3],
    ],
    _ => all.take(4).toList(),
  };
}

KeptPlace _keep(skir.ResourceId id) {
  final place = RealmPlace.of(_content, id)!;
  return KeptPlace(place: place, name: PlaceLook.of(_content, place).name);
}

/// Three ways to go between places far apart, in the real panel. The buttons
/// below it switch between them without starting over.
@widgetbook.UseCase(
  name: "Far places at hand",
  type: PlaceTray,
  path: "Library and pages/Page canvas",
)
Widget farPlacesUseCase(BuildContext context) {
  final pins = context.knobs.object.dropdown(
    label: "Pinned places",
    options: const ["Four", "None", "One", "Nine", "One was deleted"],
    initialOption: "Four",
  );
  return Story(
    [
      signedIn(ada, organization: acme),
      exampleRealm(content: _content),
      _Kept(_pins(pins)),
      const _ChosenForm(),
    ],
    states: WorldStates(
      names: const ["Pinned row", "Tabs", "Pinned board"],
      current: (ref) => ref.watch(_formProvider).index,
      go: (world, state) =>
          world.container.read(_formProvider.notifier).go(state),
    ),
    at: PanelLocation.route(
      const RealmRouteTree().surface(showcaseScope, _content.open(arrivalPage)),
    ),
  );
}

/// The board with every pinned place, open. The button below opens it again.
@widgetbook.UseCase(
  name: "Pinned board, open",
  type: PlaceBoard,
  path: "Library and pages/Page canvas",
)
Widget placeBoardUseCase(BuildContext context) => Story([
  signedIn(ada, organization: acme),
  exampleRealm(content: _content),
  _Kept(_pins("Nine").take(7).toList()),
], at: const PanelLocation.component(_OpenBoard()));

class _OpenBoard extends HookWidget {
  const _OpenBoard();

  @override
  Widget build(BuildContext context) {
    void open() => unawaited(showPlaceBoard(context, showcaseScope));
    useEffect(() {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) open();
      });
      return null;
    }, const []);
    return Center(
      child: Button(label: "Show pinned places", onPressed: open),
    );
  }
}

final _formProvider = NotifierProvider<_Form, PlaceForm>(_Form.new);

final class _Form extends Notifier<PlaceForm> {
  @override
  PlaceForm build() => PlaceForm.tray;

  void go(int form) => state = PlaceForm.values[form];
}

/// Lets the story choose the form.
final class _ChosenForm extends Trait {
  const _ChosenForm();

  @override
  Slot get slot => const Slot("place form");

  @override
  String get description => "chosen place form";

  @override
  void applyTo(WorldBuilder world) => world.overrides.add(
    placeFormProvider.overrideWith((ref) => ref.watch(_formProvider)),
  );
}

/// The person kept these places on this device before.
final class _Kept extends Trait {
  const _Kept(this.places);

  final List<KeptPlace> places;

  @override
  Slot get slot => const Slot("kept places");

  @override
  String get description => "kept ${places.map((it) => it.name).join(", ")}";

  @override
  void applyTo(WorldBuilder world) => world.onStart((started) {
    for (final shelf in PlaceShelf.values) {
      started.deviceStorage.setItem(
        KeptPlaces.storageKey(
          started.session.user!.id,
          started.requireRealm.scope,
          shelf,
        ),
        jsonEncode(places),
      );
    }
  });
}

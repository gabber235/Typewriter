import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/data/authoring/busy_page.dart";
import "package:widgetbook_workspace/stories/features/realms/presentation/realm_story.dart";
import "package:widgetbook_workspace/support/story.dart";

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

/// Pinned places above a page, in the real panel.
@widgetbook.UseCase(
  name: "Far places at hand",
  type: PlaceBar,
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
    ],
    at: PanelLocation.route(
      const RealmRouteTree().surface(showcaseScope, _content.open(arrivalPage)),
    ),
  );
}

/// The numbers a person chooses from when they pin a place, with what each does
/// to the place that stands there.
@widgetbook.UseCase(
  name: "Numbers to pin at",
  type: PlaceSpots,
  path: "Library and pages/Page canvas",
)
Widget placeSpotsUseCase(BuildContext context) {
  final pins = _pins(
    context.knobs.object.dropdown(
      label: "Pinned places",
      options: const ["Four", "None", "Nine", "One was deleted"],
      initialOption: "Four",
    ),
  );
  return Story([
    signedIn(ada, organization: acme),
    exampleRealm(content: _content),
  ], at: PanelLocation.component(_Spots(pins)));
}

class _Spots extends HookWidget {
  const _Spots(this.pins);

  final List<KeptPlace> pins;

  @override
  Widget build(BuildContext context) {
    final aim = useState<int?>(null);
    return LayoutBuilder(
      builder: (context, constraints) => Align(
        alignment: Alignment.topLeft,
        child: PlaceSpots(
          layout: SpotsLayout.of(
            context,
            min(constraints.maxWidth, SpotsLayout.widest),
          ),
          opening: const AlwaysStoppedAnimation(1),
          closedHeight: PlaceChip.heightOf(context),
          incoming: PlaceLook.of(
            _content,
            RealmPlace.of(_content, exampleResource(": welcome"))!,
          ),
          aim: aim.value,
          first: 1,
          onTurned: (index) => aim.value = index,
          onPressed: (_) {},
          spots: [
            for (var index = 0; index < KeptPlaces.most; index++)
              switch (pins.elementAtOrNull(index)) {
                null => const PlaceSpot(),
                final pin => PlaceSpot(
                  look: PlaceLook.of(_content, pin.place, name: pin.name),
                  here: index == 0,
                  does: "Replaces",
                ),
              },
          ],
        ),
      ),
    );
  }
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
    started.deviceStorage.setItem(
      KeptPlaces.storageKey(
        started.session.user!.id,
        started.requireRealm.scope,
      ),
      jsonEncode(places),
    );
  });
}

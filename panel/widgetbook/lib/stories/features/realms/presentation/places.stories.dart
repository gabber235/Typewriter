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
                  does: PinChange.replaces.short,
                  says: PinChange.replaces.at(index),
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

final _lighthouse = book("The drowned lighthouse")
    .copyWith(color: const Color(0xff1565c0));
final _books = [
  _lighthouse,
  for (final (index, name) in const [
    "Market days",
    "The smuggler's cove",
    "Letters home",
    "Storm season",
    "The cartographer",
    "Old harbour songs",
  ].indexed)
    book(name)
        .copyWith(color: HSLColor.fromAHSL(1, index * 58, 0.55, 0.5).toColor()),
];
final _harbour = tag("Harbour");
final _scene = scene(
  "The lamp goes out",
  book: _lighthouse,
  tracks: [
    track(
      "The keeper",
      kind: "personTrack",
      cues: [
        cue("Climbs the stairs", kind: "personCue", from: 60, to: 180),
        cue("Finds the lamp cold", kind: "personCue", from: 200, to: 270),
        cue("Calls for help", kind: "personCue", from: 285, to: 330),
      ],
    ),
    track(
      "The harbour",
      kind: "soundTrack",
      cues: [
        cue("Waves", kind: "soundCue", from: 0, to: 170),
        cue("Door slams", kind: "soundCue", from: 176, to: 192),
        moment("The bell", at: 272, kind: "soundCue"),
      ],
    ),
    track(
      "The lamp",
      kind: "lightTrack",
      cues: [
        cue("Lamp glows", kind: "lightCue", from: 0, to: 120),
        moment("Lamp goes out", at: 140, kind: "lightCue"),
      ],
    ),
    track(
      "Narrator",
      kind: "wordsTrack",
      cues: [
        cue("It was lit an hour ago", kind: "wordsCue", from: 205, to: 250),
        cue("Who was here?", kind: "wordsCue", from: 255, to: 300),
      ],
    ),
  ],
);

/// The board with places that are no canvas: a grid, a timeline and a form.
@widgetbook.UseCase(
  name: "Pinned board, no canvas",
  type: PlaceSketch,
  path: "Library and pages/Page canvas",
)
Widget placeSketchUseCase(BuildContext context) => Story([
  signedIn(ada, organization: acme),
  realm(books: _books, scenes: [_scene], tags: [_harbour]),
  _Kept([
    for (final (name, open) in [
      ("Library", libraryId),
      (_scene.name, _scene.sceneId),
      (_harbour.name, _harbour.tagId),
    ])
      KeptPlace(
        place: RealmPlace(open: open),
        name: name,
      ),
  ]),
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

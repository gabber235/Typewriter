import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/data/authoring/busy_page.dart";
import "package:widgetbook_workspace/data/authoring/harbour_game.dart";
import "package:widgetbook_workspace/stories/features/realms/presentation/realm_story.dart";
import "package:widgetbook_workspace/support/press.dart";
import "package:widgetbook_workspace/support/story.dart";
import "package:widgetbook_workspace/support/switchboard.dart";

const _path = "Library and pages/Page canvas";

/// Made once: the largest takes a moment, and every knob starts a new world.
final _pages = <int, AuthoringDocument>{};

AuthoringDocument _pageOf(int entries) => _pages[entries] ??= busyPage(entries);

Widget _page(
  int entries, {
  List<Trait> traits = const [],
  WorldStates? states,
}) => Story(
  [
    signedIn(ada, organization: acme),
    exampleRealm(content: _pageOf(entries)),
    ...traits,
  ],
  states: states,
  at: PanelLocation.route(
    const RealmRouteTree().surface(
      showcaseScope,
      _pageOf(entries).open(arrivalPage),
    ),
  ),
);

@widgetbook.UseCase(name: "A page of entries", type: Graph, path: _path)
Widget pageOfEntriesUseCase(BuildContext context) {
  final entries = context.knobs.object.segmented(
    label: "Entries",
    options: const [0, 1, 5, 40, 300],
    initialOption: 40,
    labelBuilder: (count) => "$count",
  );
  return _page(entries);
}

@widgetbook.UseCase(name: "Somebody else edits too", type: Graph, path: _path)
Widget editedTogetherUseCase(BuildContext context) => _page(
  5,
  states: WorldStates(
    names: const ["They move", "They rename", "They add", "They delete"],
    current: (_) => 0,
    go: (world, state) =>
        world.requireRealm.remoteChange((edit) => _changes[state](edit)),
  ),
);

skir.ValueLocation _nameOf(skir.ResourceId entry) =>
    skir.ValueLocation(resource: entry, path: editorRootPath.field("name"));

final _changes = <void Function(AuthoringEdit edit)>[
  (edit) {
    final entry = exampleResource(": calm_sea");
    final at = edit.resource(entry)?.graphRect(edit.catalog!);
    if (at != null) edit.moveGraphPlacement(entry, at.x, at.y - 2);
  },
  (edit) => edit.set(
    _nameOf(exampleResource(": welcome")),
    skir.DataValue.wrapStringValue("welcome_ashore"),
  ),
  (edit) {
    final from = exampleResource(": weather");
    final entry = skir.ResourceId(value: "entry:theirs_${const Uuid().v4()}");
    edit
      ..create(entry, blankOf(exampleResource(": calm_sea")))
      ..linkDropped(
        skir.ValueLocation(resource: entry, path: editorRootPath.field("page")),
        [arrivalPage],
      )
      ..set(_nameOf(entry), skir.DataValue.wrapStringValue("fog_rolls_in"))
      ..linkThrough(from, edit.toDocument().linkOutletsOf(from).first, entry)
      ..placeNear(entry, const Offset(15, 6));
  },
  (edit) {
    final entry = exampleResource(": storm_warning");
    if (edit.resource(entry) != null) edit.delete(entry);
  },
];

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
      ..set(_nameOf(id), skir.DataValue.wrapStringValue(name))
      ..moveGraphPlacement(id, index % 3 * 5, index < 3 ? -2 : 2);
    sound.add(id);
  }
  edit.linkDropped(
    skir.ValueLocation(resource: page, path: editorRootPath.field("elements")),
    sound,
  );
  return edit.toDocument();
}

/// What the review of the realm finds shows on the cards, near and far. Some
/// cards of the same colors have nothing wrong, and must not look as if.
@widgetbook.UseCase(name: "Entries with problems", type: Graph, path: _path)
Widget entriesWithProblemsUseCase(BuildContext context) {
  final content = ExampleRealm.troubled;
  final page = content.named
      .firstWhere((it) => it.$1.endsWith(": The fork in the road"))
      .$2;
  final document = _troubled ??= _amongSound(content.document, page);
  return Story(
    [
      signedIn(ada, organization: acme),
      exampleRealm(content: document, review: content.review),
    ],
    at: PanelLocation.route(
      const RealmRouteTree().surface(showcaseScope, document.open(page)),
    ),
  );
}

/// The panel has nothing for these types: the shape, the price and the sign
/// post all come from the extension.
@widgetbook.UseCase(
  name: "Cards an extension makes",
  type: ResourceCardFrame,
  path: _path,
)
Widget cardsOfAnExtensionUseCase(BuildContext context) {
  final content = ExampleRealm.conformance.content;
  final page = content.named
      .firstWhere((it) => it.$1.endsWith(": Everything the extension adds"))
      .$2;
  return Story(
    [
      signedIn(ada, organization: acme),
      exampleRealm(definitions: ExampleRealm.conformance),
    ],
    at: PanelLocation.route(
      const RealmRouteTree().surface(
        showcaseScope,
        content.document.open(page),
      ),
    ),
  );
}

/// Everything a player can do on this page happens with a button below it, and
/// the time runs on. What is so now is lit. What happened keeps an outline.
@widgetbook.UseCase(name: "X-ray follows a player", type: XRayCard, path: _path)
Widget xRayOnCanvasUseCase(BuildContext context) => Story(
  [
    signedIn(ada, organization: acme),
    exampleRealm(content: harbourPage),
    playersOnline(const ["Steve"]),
    remembersPlayer("Steve"),
    harbourPlays,
  ],
  states: WorldStates(
    names: [for (final act in HarbourAct.values) act.label],
    current: (ref) => ref.watch(harbourAct).index,
    go: (world, state) => world.container
        .read(harbourGame.notifier)
        .act(HarbourAct.values[state]),
  ),
  at: PanelLocation.route(
    const RealmRouteTree().surface(
      showcaseScope,
      harbourPage.open(arrivalPage),
    ),
  ),
);

/// Looking back at a run. Replay stands beside Clear below the first card of a
/// run. What began as the player joined goes on to a second page, and what began
/// with the bell ends in something that went wrong. The bar has a row for each
/// page, and on a phone one row that goes by. The buttons below the page let
/// the same thing happen again meanwhile.
@widgetbook.UseCase(name: "Replay a run", type: XRayReplayBar, path: _path)
Widget replayUseCase(BuildContext context) {
  final long = context.knobs.boolean(label: "A run of 200 events");
  return Story(
    [
      signedIn(ada, organization: acme),
      exampleRealm(content: harbourPage),
      playersOnline(const ["Steve"]),
      remembersPlayer("Steve"),
      playerSeen((ref) {
        ref.watch(happensAgain);
        return ref
            .read(happensAgain.notifier)
            .seenIn(_lookedBack[long] ??= long ? longRun(200) : lookedBackAt());
      }),
    ],
    states: WorldStates(
      names: const ["Happened once", "Happened again"],
      current: (ref) => ref.watch(happensAgain) ? 1 : 0,
      go: (world, state) =>
          world.container.read(happensAgain.notifier).turn(on: state == 1),
    ),
    presses: context.knobs.startsOpen([
      Press.on("Replay what began at Steps ashore"),
    ]),
    at: PanelLocation.route(
      const RealmRouteTree().surface(
        showcaseScope,
        harbourPage.open(arrivalPage),
      ),
    ),
  );
}

final _lookedBack = <bool, PlayerXRay>{};

/// The newest path reads first, and the others are there for who looks.
@widgetbook.UseCase(name: "X-ray with many paths", type: XRayKey, path: _path)
Widget manyPathsUseCase(BuildContext context) {
  final document = _pageOf(300);
  return _page(
    300,
    traits: [
      playersOnline(const ["Steve"]),
      remembersPlayer("Steve"),
      playerSeen((_) => _seen[document] ??= manyPaths(document, 20)),
    ],
  );
}

final _seen = Expando<PlayerXRay>();

/// All that a card tells to who points at it: what is so now, why something is
/// not, what happened and by which other paths, and what went wrong.
@widgetbook.UseCase(name: "X-ray tells of a card", type: XRayStory, path: _path)
Widget xRayTellsUseCase(BuildContext context) => Story(
  const [],
  at: PanelLocation.component(
    HookBuilder(
      builder: (context) {
        final page = useMemoized(toldOfCards);
        return Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.all(context.spacing.space6),
            child: Wrap(
              spacing: context.spacing.space4,
              runSpacing: context.spacing.space4,
              children: [
                for (final entry in cardsTold)
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: FilmColors.card,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Padding(
                      padding: EdgeInsets.all(context.spacing.space4),
                      child: XRayStory(
                        document: harbourPage,
                        entry: entry,
                        player: page.player,
                        state: page.states[entry],
                        visits: page.visitsOf(entry),
                        nameOf: cardName,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    ),
  ),
);

@widgetbook.UseCase(
  name: "A scene on its timeline",
  type: Timeline,
  path: _path,
)
Widget sceneUseCase(BuildContext context) => Story(
  [
    signedIn(ada, organization: acme),
    realm(books: [_lighthouse], pages: _aroundTheScene, scenes: [_lampGoesOut]),
    operations(const [RealmOperation.delete()]),
  ],
  at: PanelLocation.route(
    const RealmRouteTree().surface(
      showcaseScope,
      SurfaceTarget.resource(routed: _lampGoesOut.sceneId),
    ),
  ),
);

@widgetbook.UseCase(
  name: "A scene with many tracks",
  type: Timeline,
  path: _path,
)
Widget crowdedSceneUseCase(BuildContext context) => Story(
  [
    signedIn(ada, organization: acme),
    realm(books: [_lighthouse], pages: _aroundTheScene, scenes: [_storm]),
    operations(const [RealmOperation.delete()]),
  ],
  presses: context.knobs.boolean(label: "Tall tracks")
      ? [for (var press = 0; press < 2; press++) Press.on("Taller tracks")]
      : const [],
  at: PanelLocation.route(
    const RealmRouteTree().surface(
      showcaseScope,
      SurfaceTarget.resource(routed: _storm.sceneId),
    ),
  ),
);

/// A cutscene that plays for the player: it is lit where it is now, and only for
/// as long as that lasts.
@widgetbook.UseCase(name: "X-ray in a scene", type: Timeline, path: _path)
Widget playingSceneUseCase(BuildContext context) => Story(
  [
    signedIn(ada, organization: acme),
    realm(books: [_lighthouse], pages: _aroundTheScene, scenes: [_lampGoesOut]),
    operations(const [RealmOperation.delete()]),
    playersOnline(const ["Steve"]),
    remembersPlayer("Steve"),
    playerSeen(
      (ref) => switch (ref.watch(_sceneProvider)) {
        final playhead? => PlayerXRay(scenes: {_lampGoesOut.sceneId: playhead}),
        null => const PlayerXRay(),
      },
    ),
  ],
  states: WorldStates(
    names: const ["Plays", "Waits for the player", "Is over"],
    current: (ref) => switch (ref.watch(_sceneProvider)?.plays) {
      null => 2,
      final plays => plays ? 0 : 1,
    },
    go: (world, state) =>
        world.container.read(_sceneProvider.notifier).go(state),
  ),
  at: PanelLocation.route(
    const RealmRouteTree().surface(
      showcaseScope,
      SurfaceTarget.resource(routed: _lampGoesOut.sceneId),
    ),
  ),
);

final _sceneProvider = NotifierProvider<_ScenePlays, TimelinePlayhead?>(
  _ScenePlays.new,
);

/// The scene from its beginning, again and again until a person stops it.
final class _ScenePlays extends Notifier<TimelinePlayhead?> {
  static const _frames = 330;

  Timer? _end;

  @override
  TimelinePlayhead? build() {
    ref.onDispose(() => _end?.cancel());
    return _from(0);
  }

  TimelinePlayhead _from(int frame) {
    _end?.cancel();
    _end = Timer(
      Duration(
        milliseconds:
            (_frames - frame) * 1000 ~/ TimelinePlayhead.framesPerSecond,
      ),
      () => state = _from(0),
    );
    return TimelinePlayhead(player: "Steve", frame: frame, since: clock.now());
  }

  void go(int step) {
    final now = state?.at(clock.now()).floor() ?? 0;
    if (step == 0) {
      state = _from(now);
      return;
    }
    _end?.cancel();
    state = step == 2
        ? null
        : TimelinePlayhead(
            player: "Steve",
            frame: now,
            since: clock.now(),
            plays: false,
          );
  }
}

/// The book of the page with entries above, with the same pages around it.
final _lighthouse = book("The drowned lighthouse")
    .copyWith(icon: "material-symbols:sailing", color: const Color(0xff1565c0));

final _aroundTheScene = [
  for (final (name, chapter, kind) in const [
    ("Wallet", "Shared.Economy", "staticPage"),
    ("Arrival at the quay", "Act 1.The harbour", "sequencePage"),
    (
      "The keeper's request",
      "Act 1.The harbour.The lighthouse",
      "sequencePage",
    ),
    ("People of the harbour", "Shared", "manifestPage"),
  ])
    page(name, book: _lighthouse, chapter: chapter, kind: kind),
];

final _lampGoesOut = scene(
  "The lamp goes out",
  book: _lighthouse,
  chapter: "Act 1.The harbour.The lighthouse",
  tracks: [
    track(
      "The player's eyes",
      kind: "viewTrack",
      cues: [
        cue("Over the water", kind: "viewCue", from: 0, to: 90),
        cue("Up the stairs", kind: "viewCue", from: 91, to: 190),
        cue(
          "The empty lamp room",
          kind: "viewCue",
          from: 210,
          to: 320,
          cues: [
            moment("Door", at: 0, kind: "viewCue"),
            moment("Window", at: 44, kind: "viewCue"),
            moment("Lamp", at: 92, kind: "viewCue"),
          ],
        ),
      ],
    ),
    track(
      "The keeper",
      kind: "personTrack",
      cues: [
        cue(
          "Climbs the stairs",
          kind: "personCue",
          from: 60,
          to: 180,
          cues: [
            cue("Runs", kind: "personCue", from: 0, to: 45),
            cue("Out of breath", kind: "personCue", from: 46, to: 100),
            moment("Trips", at: 108, kind: "personCue"),
          ],
        ),
        cue("Finds the lamp cold", kind: "personCue", from: 200, to: 270),
        cue("Calls for help", kind: "personCue", from: 285, to: 330),
      ],
    ),
    track(
      "The harbour",
      kind: "soundTrack",
      cues: [
        cue("Waves", kind: "soundCue", from: 0, to: 330),
        cue("Door slams", kind: "soundCue", from: 176, to: 192),
        moment("The bell", at: 272, kind: "soundCue"),
      ],
    ),
    track(
      "The lamp",
      kind: "lightTrack",
      cues: [
        cue("Lamp glows", kind: "lightCue", from: 0, to: 120),
        cue("Flicker", kind: "lightCue", from: 121, to: 131),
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

final _storm = scene(
  "The night of the storm",
  book: _lighthouse,
  chapter: "Act 1.The harbour.The lighthouse",
  tracks: [
    // Too short for its name on one line, which tall tracks have room for.
    track(
      "The dog",
      kind: "personTrack",
      cues: [cue("Barks at the waves", kind: "personCue", from: 150, to: 178)],
    ),
    ..._lampGoesOut.tracks.take(4),
    track(
      "Narrator",
      kind: "wordsTrack",
      cues: [
        cue(
          "It was lit an hour ago",
          kind: "wordsCue",
          from: 40,
          to: 150,
          says:
              "It was lit an hour ago. I saw it from the boat, clear as day, "
              "and nobody has been up those stairs since the bell rang.",
        ),
        cue(
          "Who was here?",
          kind: "wordsCue",
          from: 170,
          to: 300,
          says:
              "Somebody was here before us. Look at the dust on the glass, and "
              "at the oil that is still warm. Do not touch anything.",
        ),
      ],
    ),
    for (final (name, what, from, to) in const [
      ("The fisherman", "Rows ashore", 0, 120),
      ("The mayor", "Looks away", 80, 210),
    ])
      track(
        name,
        kind: "personTrack",
        cues: [cue(what, kind: "personCue", from: from, to: to)],
      ),
    for (final (name, what, from, to) in const [
      ("Rain", "Rain on the roof", 0, 300),
      ("Thunder", "Far away", 60, 100),
    ])
      track(
        name,
        kind: "soundTrack",
        cues: [cue(what, kind: "soundCue", from: from, to: to)],
      ),
    for (final (name, what, from, to) in const [
      ("The sky", "Lightning", 58, 66),
      ("Windows", "Go dark", 140, 260),
    ])
      track(
        name,
        kind: "lightTrack",
        cues: [cue(what, kind: "lightCue", from: from, to: to)],
      ),
  ],
);

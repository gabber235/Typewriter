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

const _page = "Library and pages/Page";
const _xRay = "Library and pages/X-ray";

/// Made once: the largest takes a moment, and every knob starts a new world.
final _pages = <int, AuthoringDocument>{};

AuthoringDocument _pageOf(int entries) => _pages[entries] ??= busyPage(entries);

/// A page with few or many entries on its canvas. The buttons below it are what
/// somebody else does to them at the same time.
@widgetbook.UseCase(name: "A page of entries", type: Graph, path: _page)
Widget pageOfEntriesUseCase(BuildContext context) {
  final entries = context.knobs.object.segmented(
    label: "Entries",
    options: const [0, 1, 5, 40, 300],
    initialOption: 40,
    labelBuilder: (count) => "$count",
  );
  return Story(
    [
      signedIn(ada, organization: acme),
      exampleRealm(content: _pageOf(entries)),
    ],
    // Less than these entries have nothing for somebody else to change.
    states: entries < 5
        ? null
        : WorldStates(
            names: const [
              "Nobody else",
              "They move one",
              "They rename one",
              "They add one",
              "They delete one",
            ],
            current: (_) => 0,
            go: (world, state) {
              if (state == 0) return;
              world.requireRealm.remoteChange(_changes[state - 1]);
            },
          ),
    at: PanelLocation.route(
      const RealmRouteTree().surface(
        showcaseScope,
        _pageOf(entries).open(arrivalPage),
      ),
    ),
  );
}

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

const _plays = "Plays on this page";

/// What the chosen player does, over the page. What is so now is lit, and what
/// happened keeps an outline, the newest path brightest. Everything the player
/// can do here happens with a button below the page, and the time runs on.
@widgetbook.UseCase(name: "Following a player", type: XRayCard, path: _xRay)
Widget xRayOnCanvasUseCase(BuildContext context) {
  final plays =
      context.knobs.object.segmented(
        label: "The player",
        options: const [_plays, "Went many ways before"],
        initialOption: _plays,
      ) ==
      _plays;
  final document = plays ? harbourPage : _pageOf(300);
  return Story(
    [
      signedIn(ada, organization: acme),
      exampleRealm(content: document),
      playersOnline(const ["Steve"]),
      remembersPlayer("Steve"),
      if (plays)
        harbourPlays
      else
        playerSeen((_) => _seen[document] ??= manyPaths(document, 20)),
    ],
    states: plays
        ? WorldStates(
            names: [for (final act in HarbourAct.values) act.label],
            current: (ref) => ref.watch(harbourAct).index,
            go: (world, state) => world.container
                .read(harbourGame.notifier)
                .act(HarbourAct.values[state]),
          )
        : null,
    at: PanelLocation.route(
      const RealmRouteTree().surface(showcaseScope, document.open(arrivalPage)),
    ),
  );
}

final _seen = Expando<PlayerXRay>();

/// Looking back at a run. Replay stands beside Clear below the first card of a
/// run. What began as the player joined goes on to a second page, and what began
/// with the bell ends in something that went wrong. The bar has a row for each
/// page, and on a phone one row that goes by. The buttons below the page let
/// the same thing happen again meanwhile.
@widgetbook.UseCase(name: "Replaying a run", type: XRayReplayBar, path: _xRay)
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

/// All that a card tells to who points at it: what is so now, why something is
/// not, what happened and by which other paths, and what went wrong.
@widgetbook.UseCase(name: "What a card tells", type: XRayStory, path: _xRay)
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

/// A scene with a track for each of its actors. Tall tracks have room for more
/// of what they say.
@widgetbook.UseCase(
  name: "A scene on its timeline",
  type: Timeline,
  path: _page,
)
Widget sceneUseCase(BuildContext context) {
  final tracks = context.knobs.object.segmented(
    label: "Tracks",
    options: const ["A few", "Many", "Many, and tall"],
    initialOption: "A few",
  );
  final opened = tracks == "A few" ? _lampGoesOut : _storm;
  return Story(
    [
      signedIn(ada, organization: acme),
      realm(books: [_lighthouse], pages: _aroundTheScene, scenes: [opened]),
      operations(const [RealmOperation.delete()]),
    ],
    presses: tracks == "Many, and tall"
        ? [for (var press = 0; press < 2; press++) Press.on("Taller tracks")]
        : const [],
    at: PanelLocation.route(
      const RealmRouteTree().surface(
        showcaseScope,
        SurfaceTarget.resource(routed: opened.sceneId),
      ),
    ),
  );
}

/// A cutscene that plays for the player: it is lit where it is now, and only for
/// as long as that lasts.
@widgetbook.UseCase(name: "In a scene", type: Timeline, path: _xRay)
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

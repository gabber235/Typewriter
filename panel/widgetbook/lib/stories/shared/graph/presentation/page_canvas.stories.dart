import "dart:math" as math;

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

@widgetbook.UseCase(name: "X-ray follows a player", type: XRayCard, path: _path)
Widget xRayOnCanvasUseCase(BuildContext context) => _page(
  40,
  traits: [
    playersOnline(const ["Steve"]),
    remembersPlayer("Steve"),
    const _Runs(),
  ],
  states: WorldStates(
    names: const ["Joins", "Greeted", "Weather", "Storm", "Asks", "Breaks"],
    current: (ref) => ref.watch(_stepProvider),
    go: (world, state) =>
        world.container.read(_stepProvider.notifier).go(state),
  ),
);

final _stepProvider = NotifierProvider<_Step, int>(_Step.new);

/// How far the player came.
final class _Step extends Notifier<int> {
  @override
  int build() => 3;

  void go(int step) {
    if (state != step) state = step;
  }
}

/// The game tells what it runs for the player Steve on the page.
final class _Runs extends Trait {
  const _Runs();

  @override
  Slot get slot => const Slot("runs");

  @override
  String get description => "runs";

  @override
  void applyTo(WorldBuilder world) => world.overrides.add(
    pageRunProvider.overrideWith(
      (ref, arguments) => ref.watch(xRayProvider(arguments.$1))
          ? _runUntil(ref.watch(_stepProvider))
          : null,
    ),
  );
}

/// The way of the player up to step [count], where the last one goes wrong when
/// there is nothing after it.
PageRun _runUntil(int count) {
  // When it began, and how long it took.
  final way = [
    (": steps_ashore", "Steve joined", 0, 0),
    (": welcome", "Welcome ashore. You carry 25 coins.", 100, 4000),
    (": weather", "Went to Storm warning", 4200, 40),
    (
      ": storm_warning",
      "Black clouds gather behind the lighthouse.",
      4300,
      5200,
    ),
    (
      ": ask_about_the_light",
      "Ask the keeper why the light went out.",
      9700,
      0,
    ),
  ];
  final now = math.min(count, way.length - 1);
  final broke = count > now;
  final began = clock.now().subtract(
    Duration(milliseconds: way[now].$3 + 3000),
  );
  return PageRun(
    player: "Steve",
    steps: [
      for (final (index, (name, shown, after, took))
          in way.take(now + 1).indexed)
        RunStep(
          entry: exampleResource(name),
          from: index == 0 ? null : exampleResource(way[index - 1].$1),
          after: index == 0
              ? null
              : Duration(milliseconds: after - way[index - 1].$3),
          state: switch (index == now) {
            false => RunStepState.done,
            true when broke => RunStepState.failed,
            true => RunStepState.running,
          },
          at: began.add(Duration(milliseconds: after)),
          until: index == now && !broke
              ? null
              : began.add(Duration(milliseconds: after + took)),
          shown: index == now && broke
              ? "The keeper is not in this world."
              : shown,
          gave: switch (index) {
            1 => const {"player.name": "Steve", "coins": "25"},
            2 => const {"weather": "Storm"},
            _ => const {},
          },
        ),
    ],
  );
}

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
  at: PanelLocation.route(
    const RealmRouteTree().surface(
      showcaseScope,
      SurfaceTarget.resource(routed: _storm.sceneId),
    ),
  ),
);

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
      ("The dog", "Barks", 150, 190),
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

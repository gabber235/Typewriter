import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook_workspace/data/authoring/busy_page.dart";

/// What a person can let happen to the player on the harbour page.
enum HarbourAct {
  joins("Joins the game"),
  enters("Walks into the harbour"),
  leaves("Walks out"),
  rings("Rings the bell"),
  arrives("The boat arrives"),
  breaks("Joins, and it breaks"),
  steps("Many steps a second");

  const HarbourAct(this.label);

  final String label;
}

/// The page "Arrival at the quay" with one of each that the X-ray can meet: an
/// area with an audience in it the player is not in, a talk and a wait, a way to
/// another page, and an event that comes many times a second.
///
/// No definition the engine ships today can talk or wait on a page, so messages
/// stand in for those here.
AuthoringDocument get harbourPage => _page ??= _write();
AuthoringDocument? _page;

final _inHarbour = _added("in_the_harbour");
final _regulars = _added("regulars");
final _greets = _added("a_gull_greets_you");
final _farewell = _added("the_gulls_fly_off");
final _bell = _added("rings_the_bell");
final _talk = _added("talks_to_the_ferryman");
final _wait = _added("waits_for_the_boat");
final _aboard = _added("steps_aboard");
final _walks = _added("walks_on_the_planks");
final _creak = _added("the_planks_creak");
final _joins = exampleResource(": steps_ashore");
final _welcome = exampleResource(": welcome");
final _weather = exampleResource(": weather");
final _storm = exampleResource(": storm_warning");
final _ask = exampleResource(": ask_about_the_light");
final _reward = exampleResource(": pay_reward");
final _thanks = exampleResource(": keeper_thanks");

skir.ResourceId _added(String name) => skir.ResourceId(value: "entry:$name");

AuthoringDocument _write() {
  var edit = AuthoringEdit.fromDocument(ExampleRealm.document);
  final event = exampleResource(": steps_ashore");
  final message = exampleResource(": calm_sea");
  final added = <skir.ResourceId>[];
  void add(skir.ResourceId id, skir.ResourceId like, int x, int y) {
    edit
      ..create(id, blankOf(like))
      ..set(
        skir.ValueLocation(resource: id, path: editorRootPath.field("name")),
        skir.DataValue.wrapStringValue(id.value.substring("entry:".length)),
      )
      ..moveGraphPlacement(id, x, y);
    added.add(id);
  }

  void lead(skir.ResourceId from, skir.ResourceId to, [String? outlet]) {
    final outlets = edit.toDocument().linkOutletsOf(from);
    edit.linkThrough(
      from,
      outlets.firstWhereOrNull((it) => it.name == outlet) ?? outlets.first,
      to,
    );
  }

  add(_inHarbour, exampleResource(": in_the_harbour"), 0, 8);
  add(_greets, message, 6, 7);
  add(_farewell, message, 6, 10);
  add(_regulars, exampleResource(": regulars"), 6, 13);
  add(_bell, event, 13, 7);
  add(_talk, message, 18, 7);
  add(_wait, message, 23, 7);
  add(_aboard, message, 28, 7);
  add(_walks, event, 13, 11);
  add(_creak, message, 18, 11);
  edit = AuthoringEdit.fromDocument(edit.toDocument());
  lead(_inHarbour, _greets, "onEnter");
  lead(_inHarbour, _farewell, "onExit");
  lead(_inHarbour, _regulars, "children");
  lead(_bell, _talk);
  lead(_talk, _wait);
  lead(_wait, _aboard);
  lead(_aboard, _reward);
  lead(_ask, _reward);
  lead(_walks, _creak);
  final elements = skir.ValueLocation(
    resource: arrivalPage,
    path: editorRootPath.field("elements"),
  );
  // The example keeps audiences on pages of their own. Here they stand beside
  // what they start, so they are put on the page by hand.
  final audiences = {_inHarbour, _regulars};
  edit.linkDropped(elements, [
    for (final id in added)
      if (!audiences.contains(id)) id,
  ]);
  final document = edit.toDocument();
  skir.LinkOccurrence link(
    skir.ResourceId like,
    skir.ValueLocation at,
    skir.ResourceId to,
  ) => skir.LinkOccurrence(
    id: skir.LinkOccurrenceId(
      endpoint: document.catalog
          .referenceLocations(document.entry(like)!.content)
          .firstWhere((it) => it.path.segments.first == at.path.segments.first)
          .endpoint,
      location: at,
    ),
    source: at.resource,
    target: skir.LinkTarget(resource: to, opposite: null, inlet: null),
  );
  for (final id in audiences) {
    final page = skir.ValueLocation(
      resource: id,
      path: editorRootPath.field("page"),
    );
    edit.connect(
      link(
        arrivalPage,
        elements.item(skir.ItemId(value: "on_page_${id.value}")),
        id,
      ),
      id,
      counterpart: skir.CounterpartChoice.wrapExisting(
        link(message, page, arrivalPage),
      ),
    );
  }
  return edit.toDocument();
}

/// A game that runs for as long as its story is open, and tells the X-ray of
/// the player.
final harbourGame = NotifierProvider<HarbourGame, PlayerXRay>(HarbourGame.new);

/// What was let happen last.
final harbourAct = NotifierProvider<_LastAct, HarbourAct>(_LastAct.new);

final class _LastAct extends Notifier<HarbourAct> {
  @override
  HarbourAct build() => HarbourAct.joins;

  HarbourAct saw(HarbourAct act) => state = act;
}

final class HarbourGame extends Notifier<PlayerXRay> {
  static const _talks = Duration(seconds: 6);
  static const _waits = Duration(minutes: 5);

  Timer? _next;
  Timer? _stepping;
  var _runs = 0;
  var _moments = 0;
  var _states = <skir.ResourceId, XRayState>{};
  final _paths = <XRayTrigger, XRayPath>{};

  @override
  PlayerXRay build() {
    ref.onDispose(() {
      _next?.cancel();
      _stepping?.cancel();
    });
    _states = {
      _inHarbour: XRayState(
        entry: _inHarbour,
        holds: false,
        told: "Outside of the harbour",
      ),
      _regulars: XRayState(
        entry: _regulars,
        holds: false,
        told: "It takes 10 visits, and this is 4",
        gave: const {"visits": "4"},
      ),
    };
    _paths.clear();
    // Somebody opens the page a while after the player came.
    final joined = clock.now().subtract(const Duration(minutes: 3));
    _run(_joins, "join", "Steve joined", at: joined);
    _sailsIn(at: joined);
    return _told;
  }

  PlayerXRay get _told =>
      PlayerXRay(states: [..._states.values], paths: [..._paths.values]);

  void act(HarbourAct act) {
    ref.read(harbourAct.notifier).saw(act);
    switch (act) {
      case HarbourAct.joins:
        _run(_joins, "join", "Steve joined");
        _sailsIn();
      case HarbourAct.breaks:
        _run(_joins, "join", "Steve joined");
        _goOn(_welcome, "Welcome ashore.");
        _goOn(_weather, "No way on has any weight", failed: true);
      case HarbourAct.enters:
        if (_states[_inHarbour]!.holds) return;
        _states[_inHarbour] = XRayState(
          entry: _inHarbour,
          holds: true,
          since: clock.now(),
        );
        _run(_inHarbour, "enter", "Steve came in");
        _goOn(_greets, "Kree! Welcome to the harbour.");
      case HarbourAct.leaves:
        if (!_states[_inHarbour]!.holds) return;
        _states[_inHarbour] = XRayState(
          entry: _inHarbour,
          holds: false,
          told: "Outside of the harbour",
        );
        _run(_inHarbour, "leave", "Steve went out");
        _goOn(_farewell, "The gulls fly off.");
      case HarbourAct.rings:
        _rings();
      case HarbourAct.arrives:
        _arrives();
      case HarbourAct.steps:
        final stepping = _stepping;
        _stepping = stepping == null
            ? Timer.periodic(const Duration(milliseconds: 100), (_) {
                _run(_walks, "move", "Steve moved");
                _goOn(_creak, "Creak.");
                state = _told;
              })
            : null;
        stepping?.cancel();
    }
    state = _told;
  }

  void _sailsIn({DateTime? at}) {
    _goOn(
      _welcome,
      "Welcome ashore.",
      gave: const {"player.name": "Steve"},
      at: at,
    );
    _goOn(_weather, "Went to Storm warning", at: at);
    _goOn(_storm, "Black clouds gather behind the lighthouse.", at: at);
    _goOn(_ask, "Ask the keeper why the light went out.", at: at);
  }

  void _rings() {
    _next?.cancel();
    _states.remove(_wait);
    final trigger = _run(_bell, "ring", "Steve rang the bell");
    _goOn(_talk, "Ahoy! Where to?");
    _states[_talk] = XRayState(
      entry: _talk,
      holds: true,
      since: clock.now(),
      told: "Ahoy! Where to?",
    );
    _next = Timer(_talks, () {
      _ends(trigger, _talk);
      _goOn(_wait, "The boat comes in five minutes.", of: trigger);
      _states[_wait] = XRayState(
        entry: _wait,
        holds: true,
        since: clock.now(),
        ends: clock.now().add(_waits),
        told: "The boat comes in five minutes.",
      );
      state = _told;
    });
  }

  void _arrives() {
    final trigger = XRayTrigger(entry: _bell, event: "ring");
    if (!_states.containsKey(_wait)) return;
    _ends(trigger, _wait);
    _goOn(_aboard, "Welcome aboard.", of: trigger);
    _goOn(_reward, "Paid the keeper", of: trigger);
    _goOn(_thanks, "Thank you, that is a great help.", of: trigger);
  }

  /// What lasted on [entry] is over.
  void _ends(XRayTrigger trigger, skir.ResourceId entry) {
    _states.remove(entry);
    _paths[trigger] = _paths[trigger]!.copyWith(
      moments: [
        for (final moment in _paths[trigger]!.moments)
          if (moment.entry == entry)
            moment.copyWith(until: clock.now())
          else
            moment,
      ],
    );
  }

  XRayTrigger? _last;

  XRayTrigger _run(
    skir.ResourceId entry,
    String event,
    String told, {
    DateTime? at,
  }) {
    final trigger = XRayTrigger(entry: entry, event: event);
    _paths[trigger] = XRayPath(
      trigger: trigger,
      run: "${_runs++}",
      moments: [
        XRayMoment(
          id: "${_moments++}",
          entry: entry,
          at: at ?? clock.now(),
          event: event,
          told: told,
        ),
      ],
    );
    return _last = trigger;
  }

  /// The path [of] that trigger, or of the last one, goes on to [entry].
  void _goOn(
    skir.ResourceId entry,
    String told, {
    XRayTrigger? of,
    bool failed = false,
    Map<String, String> gave = const {},
    DateTime? at,
  }) {
    final path = _paths[of ?? _last]!;
    _paths[path.trigger] = path.copyWith(
      moments: [
        ...path.moments,
        XRayMoment(
          id: "${_moments++}",
          entry: entry,
          at: at ?? clock.now(),
          causes: {path.moments.last.id},
          failed: failed,
          told: told,
          gave: gave,
        ),
      ],
    );
  }
}

/// The [harbourGame] tells the X-ray of whoever is followed.
Trait get harbourPlays => _Plays((ref) => ref.watch(harbourGame));

/// The game tells the X-ray what [told] says.
Trait playerSeen(PlayerXRay Function(Ref ref) told) => _Plays(told);

final class _Plays extends Trait {
  const _Plays(this.told);

  final PlayerXRay Function(Ref ref) told;

  @override
  Slot get slot => const Slot("x ray");

  @override
  String get description => "harbourPlays";

  @override
  void applyTo(WorldBuilder world) => world.overrides.add(
    playerXRayProvider.overrideWith((ref, arguments) => told(ref)),
  );
}

/// What a player did a few minutes ago, for somebody who looks back at it: they
/// joined and that led to a second page, and before that they rang the bell and
/// a boat did not come.
PlayerXRay lookedBackAt() {
  final now = clock.now();
  XRayPath path(String event, Duration ago, List<_Did> did) => XRayPath(
    trigger: XRayTrigger(entry: did.first.entry, event: event),
    run: event,
    moments: [
      for (final (index, it) in did.indexed)
        XRayMoment(
          id: "$index",
          entry: it.entry,
          at: now.subtract(ago - it.after),
          until: it.lasts == null
              ? null
              : now.subtract(ago - it.after - it.lasts!),
          causes: {if (index > 0) "${index - 1}"},
          failed: it.failed,
          told: it.told,
        ),
    ],
  );
  const greeting = Duration(seconds: 4);
  const talk = Duration(seconds: 6);
  const wait = Duration(minutes: 5);
  return PlayerXRay(
    paths: [
      path("join", const Duration(minutes: 8), [
        _Did(_joins, "Steve joined"),
        _Did(_welcome, "Welcome ashore.", lasts: greeting),
        _Did(_weather, "Went to Storm warning", after: greeting),
        _Did(
          _storm,
          "Black clouds gather behind the lighthouse.",
          after: greeting,
        ),
        _Did(
          _ask,
          "Ask the keeper why the light went out.",
          after: greeting + const Duration(seconds: 3),
          lasts: wait,
        ),
        _Did(
          _reward,
          "Paid the keeper",
          after: greeting + const Duration(seconds: 3) + wait,
        ),
        _Did(
          _thanks,
          "Thank you, that is a great help.",
          after: greeting + const Duration(milliseconds: 3400) + wait,
        ),
      ]),
      path("ring", const Duration(minutes: 20), [
        _Did(_bell, "Steve rang the bell"),
        _Did(_talk, "Ahoy! Where to?", lasts: talk),
        _Did(
          _wait,
          "The boat comes in five minutes.",
          after: talk,
          lasts: wait,
        ),
        _Did(_aboard, "There is no boat", after: talk + wait, failed: true),
      ]),
    ],
  );
}

/// What the X-ray of a player [saw], until the first of it happens again.
final class HappensAgain extends Notifier<bool> {
  @override
  bool build() => false;

  bool turn({required bool on}) => state = on;

  /// [saw], or with a newer run of the first of it.
  PlayerXRay seenIn(PlayerXRay saw) {
    if (!state) return saw;
    final first = saw.paths.first;
    final since = clock.now().difference(first.moments.last.last);
    return saw.copyWith(
      paths: [
        first.copyWith(
          run: "${first.run} again",
          moments: [
            for (final moment in first.moments)
              moment.copyWith(
                at: moment.at.add(since),
                until: moment.until?.add(since),
              ),
          ],
        ),
        ...saw.paths.skip(1),
      ],
    );
  }
}

final happensAgain = NotifierProvider<HappensAgain, bool>(HappensAgain.new);

final class _Did {
  const _Did(
    this.entry,
    this.told, {
    this.after = Duration.zero,
    this.lasts,
    this.failed = false,
  });

  final skir.ResourceId entry;
  final String told;
  final Duration after;
  final Duration? lasts;
  final bool failed;
}

/// One run of [count] events that goes round over two pages, as long as the
/// game keeps of a player. It no longer has the beginning.
PlayerXRay longRun(int count) {
  final round = [_joins, _welcome, _weather, _storm, _ask, _reward, _thanks];
  final began = clock.now().subtract(Duration(seconds: count * 3));
  return PlayerXRay(
    paths: [
      XRayPath(
        trigger: XRayTrigger(entry: _joins, event: "join"),
        run: "long",
        cut: true,
        moments: [
          for (var index = 0; index < count; index++)
            XRayMoment(
              id: "$index",
              entry: round[index % round.length],
              at: began.add(Duration(seconds: index * 2)),
              causes: {if (index > 0) "${index - 1}"},
              told: "Round ${index ~/ round.length + 1}",
            ),
        ],
      ),
    ],
  );
}

/// The last [count] paths of a player through the talks of [document], the
/// newest a moment ago and the others minutes apart.
PlayerXRay manyPaths(AuthoringDocument document, int count) {
  final now = clock.now();
  final here = document.relations.ownedBy(arrivalPage).toSet();
  final leads = document.links.where((link) => here.contains(link.first));
  final next = leads.groupListsBy((link) => link.first);
  final targets = {for (final link in leads) link.second};
  final starts = here.where((it) => !targets.contains(it)).take(count);
  return PlayerXRay(
    paths: [
      for (final (index, start) in starts.indexed)
        XRayPath(
          trigger: XRayTrigger(entry: start, event: "join"),
          run: "$index",
          moments: [
            for (final (step, entry) in _wayFrom(start, next, here).indexed)
              XRayMoment(
                id: "$step",
                entry: entry,
                at: now.subtract(Duration(minutes: index * 4, seconds: 5)),
                causes: {if (step > 0) "${step - 1}"},
                told: step > 0 ? null : "Steve joined",
              ),
          ],
        ),
    ],
  );
}

List<skir.ResourceId> _wayFrom(
  skir.ResourceId start,
  Map<skir.ResourceId, List<skir.LinkProjection>> next,
  Set<skir.ResourceId> here,
) {
  final way = [start];
  while (way.length < 5) {
    final to = next[way.last]
        ?.map((link) => link.second)
        .firstWhereOrNull((it) => here.contains(it) && !way.contains(it));
    if (to == null) break;
    way.add(to);
  }
  return way;
}

/// One card of each kind that the X-ray has something to tell of.
final cardsTold = [_inHarbour, _regulars, _welcome, _weather];

/// What the [cardsTold], and what led to them, are called.
String? cardName(skir.ResourceId entry) => {
  _inHarbour: "In the harbour",
  _regulars: "Regulars",
  _welcome: "Welcome",
  _weather: "Weather",
  _joins: "Steps ashore",
  _bell: "Rings the bell",
  _walks: "Walks on the planks",
}[entry];

/// What the X-ray knows of the [cardsTold].
PageXRay toldOfCards() {
  final now = clock.now();
  XRayPath path(
    skir.ResourceId from,
    skir.ResourceId to, {
    required Duration ago,
    required String told,
    bool failed = false,
    Map<String, String> gave = const {},
  }) => XRayPath(
    trigger: XRayTrigger(entry: from, event: "starts"),
    run: from.value,
    moments: [
      XRayMoment(id: "1", entry: from, at: now.subtract(ago)),
      XRayMoment(
        id: "2",
        entry: to,
        at: now.subtract(ago - const Duration(milliseconds: 400)),
        causes: const {"1"},
        failed: failed,
        told: told,
        gave: gave,
      ),
    ],
  );
  final paths = [
    path(
      _joins,
      _welcome,
      ago: const Duration(seconds: 25),
      told: "Welcome ashore.",
      gave: const {"player.name": "Steve"},
    ),
    path(
      _bell,
      _welcome,
      ago: const Duration(minutes: 8),
      told: "Welcome ashore.",
    ),
    path(
      _walks,
      _weather,
      ago: const Duration(minutes: 2),
      told: "No way on has any weight",
      failed: true,
    ),
  ];
  return PageXRay.of(
    PlayerXRay(
      states: [
        XRayState(
          entry: _inHarbour,
          holds: true,
          since: now.subtract(const Duration(minutes: 3)),
        ),
        XRayState(
          entry: _regulars,
          holds: false,
          told: "It takes 10 visits, and this is 4",
          gave: const {"visits": "4"},
        ),
      ],
      paths: paths,
    ),
    const XRayMemory().heard(paths),
    player: "Steve",
    page: arrivalPage,
    owns: (_) => true,
  );
}

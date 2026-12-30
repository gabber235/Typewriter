import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "page_xray.freezed.dart";
part "page_xray.g.dart";

/// What one path did on one entry.
@freezed
abstract class XRayVisit with _$XRayVisit {
  const factory XRayVisit({
    required RememberedPath path,

    /// How many paths on the page are newer than this one.
    required int rank,

    /// The last time the path came by.
    required XRayMoment moment,

    /// How many times it did.
    required int times,

    /// What led to [moment], as far as that is known.
    required List<XRayMoment> causes,

    /// Whether the page shows nothing of the path before this.
    required bool first,

    /// How long after the first event of the path [moment] came, while a person
    /// looks back at that path.
    Duration? into,

    /// Where the path came from and went on to, beyond the page.
    @Default(<skir.ResourceId>[]) List<skir.ResourceId> before,
    @Default(<skir.ResourceId>[]) List<skir.ResourceId> after,
  }) = _XRayVisit;

  const XRayVisit._();

  /// Whether this is what began the path.
  bool get begins => moment.entry == path.trigger.entry && causes.isEmpty;
}

/// What the X-ray shows of a player on one page: what is so now, and the last
/// path of every trigger that came by.
@freezed
abstract class PageXRay with _$PageXRay {
  factory PageXRay({
    /// What the player is called.
    required String player,
    @Default(<skir.ResourceId, XRayState>{})
    Map<skir.ResourceId, XRayState> states,

    /// The newest first, with only what happened on the page.
    @Default(<RememberedPath>[]) List<RememberedPath> paths,

    /// The entries by which a path came in or went on, with the one it came
    /// from or went to.
    @Default(<(XRayTrigger, skir.ResourceId, skir.ResourceId)>{})
    Set<(XRayTrigger, skir.ResourceId, skir.ResourceId)> doors,

    /// Where the page is, for a scene that plays.
    TimelinePlayhead? playhead,

    /// The run that a person looks back at. Then all the rest is as it was at
    /// that moment.
    XRayReplay? replay,
  }) = _PageXRay;

  PageXRay._();

  /// What [told] and [memory] say about the [page] that holds what [owns] says.
  factory PageXRay.of(
    PlayerXRay told,
    XRayMemory memory, {
    required String player,
    required skir.ResourceId page,
    required bool Function(skir.ResourceId entry) owns,
    XRayReplay? replay,
  }) {
    final paths = <RememberedPath>[];
    final doors = <(XRayTrigger, skir.ResourceId, skir.ResourceId)>{};
    for (final it in memory.paths.values) {
      final here = [
        for (final moment in it.moments)
          if (owns(moment.entry)) moment,
      ];
      if (here.isEmpty) continue;
      paths.add(it.copyWith(path: it.path.copyWith(moments: here)));
      final byId = {for (final moment in it.moments) moment.id: moment};
      for (final moment in it.moments) {
        for (final cause in moment.causes) {
          final from = byId[cause]?.entry;
          if (from == null || owns(from) == owns(moment.entry)) continue;
          doors.add((it.trigger, from, moment.entry));
        }
      }
    }
    return PageXRay(
      player: player,
      states: {
        for (final state in told.states)
          if (owns(state.entry)) state.entry: state,
      },
      paths: paths.sorted((a, b) => b.last.compareTo(a.last)),
      doors: doors,
      playhead: told.scenes[page],
      replay: replay,
    );
  }

  /// Every path that came by [entry], the newest first.
  List<XRayVisit> visitsOf(skir.ResourceId entry) => _visits[entry] ?? const [];

  late final Map<skir.ResourceId, List<XRayVisit>> _visits = () {
    final visits = <skir.ResourceId, List<XRayVisit>>{};
    for (final (rank, path) in paths.indexed) {
      final byId = {for (final moment in path.moments) moment.id: moment};
      final by = path.moments.groupListsBy((moment) => moment.entry);
      for (final MapEntry(key: entry, value: moments) in by.entries) {
        final moment = moments.last;
        (visits[entry] ??= []).add(
          XRayVisit(
            path: path,
            rank: rank,
            moment: moment,
            times: moments.length,
            first: entry == path.moments.first.entry,
            into: switch (replay) {
              final replay? => moment.at.difference(
                replay.steps.first.moment.at,
              ),
              null => null,
            },
            causes: [for (final cause in moment.causes) ?byId[cause]],
            before: [
              for (final (trigger, from, to) in doors)
                if (trigger == path.trigger && to == entry) from,
            ],
            after: [
              for (final (trigger, from, to) in doors)
                if (trigger == path.trigger && from == entry) to,
            ],
          ),
        );
      }
    }
    return visits;
  }();

  /// What the parts of the formulas in [entry] gave the last time, by how each
  /// is written, or null when it did nothing for the player.
  Map<String, String>? gaveOf(skir.ResourceId entry) {
    final state = states[entry];
    final moment = visitsOf(entry).firstOrNull?.moment;
    if (state == null && moment == null) return null;
    return {...?moment?.gave, ...?state?.gave};
  }

  /// How this looks on the graph of the page, which has these [lines].
  GraphTrail trail(Iterable<PortableResourceEdge> lines) {
    final between = <(skir.ResourceId, skir.ResourceId), List<String>>{};
    for (final line in lines) {
      (between[(line.source, line.target)] ??= []).add(line.id);
    }
    final trail = GraphTrail.of(
      holds: {
        for (final state in states.values)
          if (state.holds) GraphIdentifier(state.entry.value),
      },
      ways: [for (final path in paths) _wayOf(path, between)],
    );
    return replay?.over(trail, between) ?? trail;
  }

  GraphWay _wayOf(
    RememberedPath path,
    Map<(skir.ResourceId, skir.ResourceId), List<String>> between,
  ) {
    // A trigger that keeps running looks the same every time.
    final repeats = path.times > 1;
    final names = {
      for (final (index, moment) in path.moments.indexed)
        moment.id: repeats ? "$index" : moment.id,
    };
    final entries = {
      for (final moment in path.moments) moment.id: moment.entry,
    };
    return GraphWay(
      id: "${path.trigger.entry.value} ${path.trigger.event}",
      run: repeats ? "" : path.path.run,
      steps: [
        for (final moment in path.moments)
          GraphStep(
            id: names[moment.id]!,
            element: GraphIdentifier(moment.entry.value),
            after: {for (final cause in moment.causes) ?names[cause]},
            lines: {
              for (final cause in moment.causes)
                if (entries[cause] case final from?)
                  ...?between[(from, moment.entry)],
            },
            broken: moment.failed,
            comesIn: doors.any(
              (it) => it.$1 == path.trigger && it.$3 == moment.entry,
            ),
            goesOn: doors.any(
              (it) => it.$1 == path.trigger && it.$2 == moment.entry,
            ),
          ),
      ],
    );
  }
}

/// Says what the parts of the formulas in [entry] gave the last time, for a
/// formula that is open, or null when it did nothing for the player.
///
/// It is the same watcher as long as nothing changed, so a formula asks again
/// only for something new.
@riverpod
FormulaWatcher? xRayValues(
  Ref ref,
  AuthoringScope scope,
  skir.ResourceId page,
  skir.ResourceId entry,
) {
  final gave = ref.watch(
    pageXRayProvider(scope, page).select((page) => _Gave(page?.gaveOf(entry))),
  );
  final values = gave.values;
  if (values == null) return null;
  return (source, part) async => values[part.textInside(source)];
}

/// Equal to another one with the same [values].
@freezed
abstract class _Gave with _$Gave {
  const factory _Gave(Map<String, String>? values) = __Gave;
}

/// Forgets every path that came by [page]. What is so now stays.
void clearPageXRay(WidgetRef ref, AuthoringScope scope, skir.ResourceId page) {
  final player = ref.read(chosenPlayerProvider(scope));
  final xray = ref.read(pageXRayProvider(scope, page));
  if (player == null || xray == null) return;
  ref.read(xRayMemoriesProvider(scope, player.player).notifier).clear([
    for (final path in xray.paths) path.trigger,
  ]);
}

/// What the X-ray shows on [page], or null while it is off or the game tells
/// nothing.
@riverpod
PageXRay? pageXRay(Ref ref, AuthoringScope scope, skir.ResourceId page) {
  if (!ref.watch(xRayProvider(scope))) return null;
  final player = ref.watch(chosenPlayerProvider(scope));
  if (player == null) return null;
  final told = ref.watch(playerXRayProvider(scope, player.player));
  if (told == null) return null;
  final relations = ref.watch(
    workingAuthoringDocumentProvider(scope)
        .select((document) => document.value?.relations),
  );
  if (relations == null) return null;
  final name =
      ref.watch(chosenTargetProvider(scope))?.name ??
      player.name ??
      "this player";
  bool owns(skir.ResourceId entry) => relations.ownerOf(entry) == page;
  final replay = ref.watch(xRayReplayingProvider(scope));
  final shown =
      replay?.on(page, player: name, owns: owns) ??
      PageXRay.of(
        told,
        ref.watch(xRayMemoriesProvider(scope, player.player)),
        player: name,
        page: page,
        owns: owns,
      );
  return ref.watch(xRaySaidProvider(scope))?.on(shown) ?? shown;
}

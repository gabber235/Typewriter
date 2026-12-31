import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "xray_replay.freezed.dart";
part "xray_replay.g.dart";

/// One event of a run that a person looks back at.
@freezed
abstract class XRayReplayStep with _$XRayReplayStep {
  const factory XRayReplayStep({
    required XRayMoment moment,

    /// The page it was on, or null when that is gone.
    required skir.ResourceId? page,

    /// The step at which it was over, or its own when it took no time.
    required int over,
  }) = _XRayReplayStep;
}

/// A run that a person looks back at, event by event.
///
/// It is the run as it was when they asked for it. When the same thing happens
/// again meanwhile, that does not come between.
@freezed
abstract class XRayReplay with _$XRayReplay {
  const factory XRayReplay({
    required RememberedPath path,
    required List<XRayReplayStep> steps,
    required ReplayPosition position,

    /// The last step that happened at the moment.
    @Default(0) int reached,

    /// Whether the same thing happened again since.
    @Default(false) bool again,
  }) = _XRayReplay;

  const XRayReplay._();

  factory XRayReplay.of(
    RememberedPath path, {
    required skir.ResourceId? Function(skir.ResourceId entry) pageOf,
    bool still = false,
  }) {
    final moments = path.moments;
    int overOf(int index) {
      final until = moments[index].until;
      if (until == null || !until.isAfter(moments[index].at)) return index;
      for (var later = index + 1; later < moments.length; later++) {
        if (!moments[later].at.isBefore(until)) return later;
      }
      return moments.length;
    }

    final steps = [
      for (final (index, moment) in moments.indexed)
        XRayReplayStep(
          moment: moment,
          page: pageOf(moment.entry),
          over: overOf(index),
        ),
    ];
    return XRayReplay(
      path: path,
      steps: steps,
      position: ReplayPosition(
        steps.length,
        still: still,
        turns: {
          for (var index = 1; index < steps.length; index++)
            if (steps[index].page != steps[index - 1].page) index,
        },
      ),
    );
  }

  XRayReplayStep get now => steps[reached];

  /// How long after the first event [step] came.
  Duration timeOf(int step) =>
      steps[step].moment.at.difference(steps.first.moment.at);

  /// Whether [step] lasts at the moment.
  bool lasts(int step) => step <= reached && reached < steps[step].over;

  /// The [page] as it was at the moment, with nothing of any other run.
  PageXRay on(
    skir.ResourceId page, {
    required String player,
    required bool Function(skir.ResourceId entry) owns,
  }) => PageXRay.of(
    PlayerXRay(
      states: [
        for (final (index, step) in steps.indexed)
          if (lasts(index))
            XRayState(
              entry: step.moment.entry,
              holds: true,
              told: step.moment.told,
            ),
      ],
    ),
    XRayMemory(
      paths: {
        path.trigger: path.copyWith(
          path: path.path.copyWith(
            moments: path.moments.take(reached + 1).toList(),
          ),
        ),
      },
    ),
    player: player,
    page: page,
    owns: owns,
    replay: this,
  );

  /// The [trail] of a page at the moment: each outline as old as it is in
  /// steps, and the light where the [position] is. The page has the lines
  /// [between] two entries.
  GraphTrail over(
    GraphTrail trail,
    Map<(skir.ResourceId, skir.ResourceId), List<String>> between,
  ) {
    final entries = {
      for (final step in steps) step.moment.id: step.moment.entry,
    };
    final lines = [
      for (final step in steps)
        {
          for (final cause in step.moment.causes)
            ...?between[(entries[cause], step.moment.entry)],
        },
    ];
    final elements = [
      for (final step in steps) GraphIdentifier(step.moment.entry.value),
    ];
    final fresh = <GraphIdentifier, double>{};
    final freshLines = <String, double>{};
    for (var step = reached; step >= 0; step--) {
      final left = GraphTrail.freshOf(reached - step);
      fresh.putIfAbsent(elements[step], () => left);
      for (final line in lines[step]) {
        freshLines.putIfAbsent(line, () => left);
      }
    }
    final here = elements[reached];
    return trail.copyWith(
      elements: {
        for (final MapEntry(key: id, value: glow) in trail.elements.entries)
          id: glow.fresh == 0 ? glow : glow.copyWith(fresh: fresh[id]!),
      },
      lines: freshLines,
      light: _ReplayLight(position, elements: elements, lines: lines),
      here: trail.elements.containsKey(here) ? here : null,
    );
  }
}

/// Puts the light of a trail where a [ReplayPosition] is, on the way there and
/// on the way back.
@immutable
class _ReplayLight implements GraphTrailMoves {
  const _ReplayLight(
    this.position, {
    required this.elements,
    required this.lines,
  });

  final ReplayPosition position;

  /// Of every step, the element and the lines that led to it.
  final List<GraphIdentifier> elements;
  final List<Set<String>> lines;

  /// The event it rests on keeps a little of its flash, so it stands out.
  static const _rests = 0.3;

  @override
  bool get moves => position.value % 1 != 0;

  @override
  double? sinceArrival(GraphIdentifier element) {
    for (var step = position.reached; step >= 0; step--) {
      if (elements[step] != element) continue;
      final gone = position.value - (step - 1 + ReplayPosition.arrives);
      const tail = 1 - ReplayPosition.arrives;
      return gone < tail
          ? max(0, gone) / tail * _rests
          : _rests + (gone - tail);
    }
    return null;
  }

  @override
  Iterable<(String, double)> get travels sync* {
    final to = position.value.ceil();
    if (to == position.value || to >= lines.length) return;
    final gone = (position.value - (to - 1)) / ReplayPosition.arrives;
    final shown = gone <= 1
        ? gone
        : 1 + (gone - 1) / (1 / ReplayPosition.arrives - 1) * 0.5;
    for (final line in lines[to]) {
      yield (line, shown);
    }
  }

  @override
  void addListener(VoidCallback listener) => position.addListener(listener);

  @override
  void removeListener(VoidCallback listener) =>
      position.removeListener(listener);

  static const _equality = DeepCollectionEquality();

  @override
  bool operator ==(Object other) =>
      other is _ReplayLight &&
      identical(other.position, position) &&
      _equality.equals(other.lines, lines);

  @override
  int get hashCode => identityHashCode(position);
}

/// The run that a person looks back at in a realm, or null without one.
///
/// It opens the page of the event it is at. A person who goes elsewhere stays
/// there: it stops, until they go on with it. It ends when the run is cleared,
/// when another player is chosen and when the X-ray goes off.
@riverpod
class XRayReplaying extends _$XRayReplaying {
  /// How long a hand rests on an event before the page of it opens, so that a
  /// drag over many pages does not open them all.
  static const _calm = Duration(milliseconds: 120);

  /// How often the page follows a hand that goes over many events. The bar and
  /// the light on a line follow it all the time.
  static const _often = Duration(milliseconds: 60);

  ProviderSubscription<XRayMemory>? _memory;
  ProviderSubscription<skir.ResourceId?>? _page;
  Timer? _opening;
  Timer? _following;
  ReplayPosition? _position;

  /// The page it opened last. Any other one was opened by a person.
  skir.ResourceId? _opened;

  /// Whether the page of the event it is at did not open, as it was only on its
  /// way over that.
  var _passed = false;

  @override
  XRayReplay? build(AuthoringScope scope) {
    ref
      ..keepAlive()
      ..onDispose(_letGo)
      ..listen(
        chosenPlayerProvider(scope).select((it) => it?.player),
        (_, _) => close(),
      )
      ..listen(xRayProvider(scope), (_, on) {
        if (!on) close();
      });
    return null;
  }

  /// Looks back at the last run of [trigger] from its first event, and plays it
  /// unless a person wants things [still].
  void open(XRayTrigger trigger, {required bool still}) {
    final player = ref.read(chosenPlayerProvider(scope))?.player;
    final relations = ref
        .read(workingAuthoringDocumentProvider(scope))
        .value
        ?.relations;
    if (player == null || relations == null) return;
    final memory = xRayMemoriesProvider(scope, player);
    final path = ref.read(memory).paths[trigger];
    if (path == null) return;
    close();
    _memory = ref.listen(memory, (_, now) {
      switch (now.paths[trigger]?.path.run) {
        case null:
          close();
        case final run when run != path.path.run && !state!.again:
          state = state!.copyWith(again: true);
        case _:
      }
    });
    // Also outside the realm, where nothing shows this any more.
    _page = ref.container.listen(routedResourceProvider(scope), (_, page) {
      if (page == null || page != _opened) _stay();
    });
    final replay = XRayReplay.of(path, pageOf: relations.ownerOf, still: still);
    _position = replay.position..addListener(_moved);
    state = replay;
    _showPage();
    // The bar comes in first.
    if (!still) replay.position.play(wait: 0.9);
  }

  /// Looks back at the newest run of what is in view now.
  void openNewest({required bool still}) {
    if (state case final state?) open(state.path.trigger, still: still);
  }

  void close() {
    if (state == null) return;
    _letGo();
    state = null;
  }

  void _letGo() {
    _opening?.cancel();
    _following?.cancel();
    _following = null;
    _opened = null;
    _passed = false;
    _memory?.close();
    _memory = null;
    _page?.close();
    _page = null;
    _position
      ?..removeListener(_moved)
      ..end();
    _position = null;
  }

  /// Leaves a person on the page they went to.
  void _stay() {
    _opening?.cancel();
    _following?.cancel();
    _following = null;
    _opened = null;
    _passed = false;
    final position = state!.position;
    state = state!.copyWith(reached: position.reached);
    position.stay();
  }

  void _moved() {
    if (_following != null) return;
    final position = state!.position;
    final stops = _passed && !position.passesBy;
    if (position.reached == state!.reached && !stops) return;
    _follow();
    if (position.held || position.passesBy) {
      _following = Timer(_often, () {
        _following = null;
        _moved();
      });
    }
  }

  void _follow() {
    state = state!.copyWith(reached: state!.position.reached);
    _showPage();
  }

  void _showPage() {
    _opening?.cancel();
    _passed = state!.position.passesBy;
    final page = state!.now.page;
    if (_passed ||
        page == null ||
        ref.read(routedResourceProvider(scope)) == page) {
      return;
    }
    void go() {
      _opened = page;
      unawaited(
        ref
            .read(realmSurfaceNavigationProvider)
            .open(
              scope,
              page,
              selects: false,
              isCurrent: () =>
                  ref.mounted && _opened == page && state?.now.page == page,
            ),
      );
    }

    state!.position.held ? _opening = Timer(_calm, go) : go();
  }
}

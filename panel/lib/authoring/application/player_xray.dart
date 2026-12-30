import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "player_xray.freezed.dart";
part "player_xray.g.dart";

/// Whether something about an entry is so for a player now: they are in an
/// audience, a talk or a scene plays for them, a wait has not ended yet.
///
/// It comes from the live values the game keeps of an entry and a player, never
/// from a record of what happened. So nobody who writes an entry says that it
/// is one that can last.
@freezed
abstract class XRayState with _$XRayState {
  const factory XRayState({
    required skir.ResourceId entry,
    required bool holds,

    /// Since when, where the game knows.
    DateTime? since,

    /// When it ends by itself, such as a wait.
    DateTime? ends,

    /// What it is to the player in words, or why it is not so.
    String? told,
    @Default(<String, String>{}) Map<String, String> gave,
  }) = _XRayState;
}

/// One thing that an entry did for a player, at one moment.
@freezed
abstract class XRayMoment with _$XRayMoment {
  const factory XRayMoment({
    /// The occurrence it was recorded under.
    required String id,
    required skir.ResourceId entry,
    required DateTime at,

    /// What came to the entry.
    @Default("") String event,

    /// When it was over, for what took a while.
    DateTime? until,

    /// The moments that led to it. Two equal starts become one with both.
    @Default(<String>{}) Set<String> causes,
    @Default(false) bool failed,

    /// What it came to for the player, in words.
    String? told,

    /// What the parts of its formulas gave, by how each part is written.
    @Default(<String, String>{}) Map<String, String> gave,
  }) = _XRayMoment;

  const XRayMoment._();

  /// The last that is known of it, from which its age counts.
  DateTime get last => until ?? at;
}

/// What began a path: an event that came to an entry. A type can keep several
/// events in one history, which then has its own name.
@freezed
abstract class XRayTrigger with _$XRayTrigger {
  const factory XRayTrigger({
    required skir.ResourceId entry,
    required String event,
  }) = _XRayTrigger;
}

/// Everything that followed from one time that [trigger] ran.
@freezed
abstract class XRayPath with _$XRayPath {
  const factory XRayPath({
    required XRayTrigger trigger,

    /// The occurrence it all follows from.
    required String run,

    /// In the order they happened.
    required List<XRayMoment> moments,

    /// Whether the game no longer has what came before the first of them.
    @Default(false) bool cut,
  }) = _XRayPath;
}

/// All that the game tells of one player now.
@freezed
abstract class PlayerXRay with _$PlayerXRay {
  const factory PlayerXRay({
    @Default(<XRayState>[]) List<XRayState> states,

    /// The last ones it still has records of, in any order.
    @Default(<XRayPath>[]) List<XRayPath> paths,

    /// Where each scene is that plays for them, by its page.
    @Default(<skir.ResourceId, TimelinePlayhead>{})
    Map<skir.ResourceId, TimelinePlayhead> scenes,
  }) = _PlayerXRay;
}

/// The last path of one trigger.
@freezed
abstract class RememberedPath with _$RememberedPath {
  const factory RememberedPath({
    required XRayPath path,

    /// How many times in a row it ran, each soon after the one before.
    @Default(1) int times,

    /// When the first of those began.
    DateTime? began,
  }) = _RememberedPath;

  const RememberedPath._();

  XRayTrigger get trigger => path.trigger;
  List<XRayMoment> get moments => path.moments;

  DateTime get last => moments.map((it) => it.last).max;

  /// How often it runs, since the first of its [times], or 0 for a single one.
  double get perSecond {
    final took = moments.first.at.difference(began ?? moments.first.at);
    if (times < 2 || took <= Duration.zero) return 0;
    return (times - 1) * Duration.microsecondsPerSecond / took.inMicroseconds;
  }
}

/// The last path of every trigger of one player. The game forgets its records
/// after a while, so the panel keeps these.
///
/// A path stays until the same trigger runs again, or a person clears it.
@freezed
abstract class XRayMemory with _$XRayMemory {
  const factory XRayMemory({
    @Default(<XRayTrigger, RememberedPath>{})
    Map<XRayTrigger, RememberedPath> paths,

    /// Up to when a person cleared a path, by the clock of the game.
    @Default(<XRayTrigger, DateTime>{}) Map<XRayTrigger, DateTime> cleared,
  }) = _XRayMemory;

  const XRayMemory._();

  /// Runs that begin this soon after each other are one that goes on.
  static const _soon = Duration(seconds: 2);

  XRayMemory heard(Iterable<XRayPath> told) {
    final paths = {...this.paths};
    for (final path in told) {
      final now = _uncleared(path);
      if (now.moments.isEmpty) continue;
      final before = paths[path.trigger];
      final after = _after(before, now);
      if (after != null) paths[path.trigger] = after;
    }
    return mapEquals(paths, this.paths) ? this : copyWith(paths: paths);
  }

  /// What a person cleared stays away, but not what came after that.
  XRayPath _uncleared(XRayPath path) => switch (cleared[path.trigger]) {
    final until? => path.copyWith(
      moments: [
        for (final moment in path.moments)
          if (moment.last.isAfter(until)) moment,
      ],
      cut: path.cut || path.moments.any((it) => !it.last.isAfter(until)),
    ),
    null => path,
  };

  /// What [now] makes of [before], or null when it is about an earlier run.
  static RememberedPath? _after(RememberedPath? before, XRayPath now) {
    if (before == null) return RememberedPath(path: now);
    if (before.path.run == now.run) {
      final moments = {
        for (final moment in before.moments) moment.id: moment,
        for (final moment in now.moments) moment.id: moment,
      };
      return before.copyWith(
        path: now.copyWith(
          moments: moments.values.sortedBy((moment) => moment.at),
          cut: before.path.cut && now.cut,
        ),
      );
    }
    final apart = now.moments.first.at.difference(before.moments.first.at);
    if (apart.isNegative) return null;
    if (apart > _soon) return RememberedPath(path: now);
    return RememberedPath(
      path: now,
      times: before.times + 1,
      began: before.began ?? before.moments.first.at,
    );
  }

  XRayMemory clear(Iterable<XRayTrigger> triggers) {
    final gone = {
      for (final trigger in triggers)
        if (paths[trigger] case final path?) trigger: path.last,
    };
    return copyWith(
      paths: {
        for (final MapEntry(:key, :value) in paths.entries)
          if (!gone.containsKey(key)) key: value,
      },
      cleared: {...cleared, ...gone},
    );
  }
}

/// What the game tells of [player] while the X-ray is on.
///
/// The engine records what it did and why (`ReadEvidence`) and knows what is so
/// now, but nobody may read either yet, as no part gives the right to. Until
/// then it tells nothing.
@riverpod
PlayerXRay? playerXRay(
  Ref ref,
  AuthoringScope scope,
  skir.PrincipalId player,
) => null;

/// Remembers the paths of one player for as long as this tab is open, also
/// while another player or another page shows.
@riverpod
class XRayMemories extends _$XRayMemories {
  /// A trigger that keeps running moves its count on this often.
  static const _calm = Duration(seconds: 1);

  Timer? _waiting;
  XRayMemory? _next;

  @override
  XRayMemory build(AuthoringScope scope, skir.PrincipalId player) {
    ref
      ..keepAlive()
      ..onDispose(() => _waiting?.cancel())
      ..listen(
        playerXRayProvider(scope, player),
        (_, told) => _hear(told?.paths ?? const []),
      );
    return const XRayMemory().heard(
      _kept(ref.read(playerXRayProvider(scope, player))?.paths ?? const []),
    );
  }

  Iterable<XRayPath> _kept(List<XRayPath> told) {
    final said = ref.read(xRaySaidProvider(scope));
    return said == null ? told : told.map(said.kept);
  }

  void _hear(List<XRayPath> told) {
    final next = (_next ?? state).heard(_kept(told));
    if (next == state) return;
    if (!_onlyRepeats(next)) return _show(next);
    _next = next;
    _waiting ??= Timer(_calm, () {
      if (_next case final next?) _show(next);
    });
  }

  bool _onlyRepeats(XRayMemory next) => next.paths.entries.every(
    (it) => state.paths[it.key] == it.value || it.value.times > 1,
  );

  void _show(XRayMemory next) {
    _waiting?.cancel();
    _waiting = _next = null;
    state = next;
  }

  void clear(Iterable<XRayTrigger> triggers) =>
      _show((_next ?? state).clear(triggers));
}

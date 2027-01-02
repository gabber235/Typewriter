import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";

/// A draft a person left behind on the page [at], which saves as slowly as a
/// real one.
final class DraftLeft {
  const DraftLeft(
    this.label, {
    required this.at,
    this.refused,
    this.needs,
    this.facts = const [],
  });

  final String label;

  /// Where it was made, and where opening it leads.
  final PageRouteInfo at;

  /// Why the server refused it the first time. Trying again works.
  final String? refused;

  /// What a person has to fill in before it can be saved.
  final String? needs;
  final List<WorkFact> facts;
}

/// An invite link of which the answer got lost. Another try could make a second
/// one, so a person has to look.
const lostInvite = _LostAnswer(
  "Make an invite link",
  replay: SubmissionReplay.unsupported,
  check: "Look for it under Invite links on the People page.",
);

/// A change of which the answer got lost. Trying again brings it.
const lostAnswer = _LostAnswer(
  "Name of the event server",
  replay: SubmissionReplay.identicalRequest,
);

/// The user left [drafts] behind in the organization.
Trait leftDrafts(List<DraftLeft> drafts) => _LeftDrafts(drafts);

class _LeftDrafts extends Trait {
  const _LeftDrafts(this.drafts);

  final List<DraftLeft> drafts;

  @override
  Slot get slot => const Slot("left drafts");

  @override
  String get description => "leftDrafts";

  @override
  void applyTo(WorldBuilder world) => _onceInOrganization(world, (started) {
    final router = started.container.read(navigationRouterProvider);
    for (final draft in drafts) {
      started.container
          .read(localWorkProvider.notifier)
          .register(
            _DraftDriver(draft),
            destination: _PageDestination(router, draft.at),
          );
    }
  });
}

class _LostAnswer extends Trait {
  const _LostAnswer(this.label, {required this.replay, this.check});

  final String label;
  final SubmissionReplay replay;
  final String? check;

  @override
  Slot get slot => Slot("lost answer: $label");

  @override
  String get description => "lostAnswer";

  @override
  void applyTo(WorldBuilder world) => _onceInOrganization(world, (started) {
    var lost = true;
    started.container
        .read(localWorkProvider.notifier)
        .start(
          PreparedCommit<bool>(
            id: label,
            label: label,
            replay: replay,
            check: check,
            send: () async {
              if (!lost) {
                await Future<void>.delayed(_answersAfter);
                return const SubmissionResult.confirmed(true);
              }
              lost = false;
              return SubmissionResult.uncertain(
                message: "No answer in time",
                cause: TimeoutException("No answer"),
                stackTrace: StackTrace.current,
              );
            },
          ),
        );
  });
}

const _answersAfter = Duration(milliseconds: 1400);

/// Work belongs to the organization it was made in, so it is made once the
/// panel is there.
void _onceInOrganization(WorldBuilder world, void Function(World) make) =>
    world.onStart((started) {
      var made = false;
      final subscription = started.container.listen(localWorkScopeProvider, (
        _,
        scope,
      ) {
        if (made || scope.organizationId == null) return;
        made = true;
        // The session of a new scope starts after this notification.
        scheduleMicrotask(() => make(started));
      }, fireImmediately: true);
      started.addCleanup(subscription.close);
    });

final class _PageDestination extends WorkDestination {
  _PageDestination(this._router, this._page);

  final NavigationRouter _router;
  final PageRouteInfo _page;

  @override
  bool get isCurrent => false;

  @override
  Future<void> open() => _router.navigate(_page);
}

/// What is left of a draft, from left behind to saved or thrown away.
final class _DraftDriver extends ChangeNotifier implements WorkDriver {
  _DraftDriver(this._draft)
    : _state = _draft.refused == null
          ? _DraftState.waiting
          : _DraftState.refused;

  final DraftLeft _draft;
  _DraftState _state;
  bool _disposed = false;

  @override
  late final id = WorkDriverId(domain: "draft", scope: _draft.label);

  @override
  WorkDriverSnapshot get snapshot => WorkDriverSnapshot(
    entries: [
      if (_state != _DraftState.gone)
        WorkEntryState(
          id: WorkEntryId(driver: id, identity: _draft.label),
          label: _draft.label,
          phase: switch (_state) {
            _DraftState.saving => "Saving",
            _DraftState.refused => _draft.refused!,
            _ => _draft.needs ?? "You changed this and did not save it.",
          },
          hasWork: true,
          canSave: _state == _DraftState.waiting && _draft.needs == null,
          canDiscard: _state != _DraftState.saving,
          canRetry: _state == _DraftState.refused,
          saving: _state == _DraftState.saving,
          needsAttention: _state == _DraftState.refused,
          needsInput: _draft.needs != null,
          blocksNavigation: true,
          details: _draft.facts,
        ),
    ],
  );

  void _become(_DraftState next) {
    if (_disposed) return;
    _state = next;
    notifyListeners();
  }

  @override
  Future<void> save(WorkEntryId entry) async {
    _become(_DraftState.saving);
    await Future<void>.delayed(_answersAfter);
    _become(_DraftState.gone);
  }

  @override
  Future<void> retry(WorkEntryId entry) => save(entry);

  @override
  bool discard(WorkEntryId entry) {
    _become(_DraftState.gone);
    return true;
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

enum _DraftState { waiting, saving, refused, gone }

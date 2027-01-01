import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook_workspace/data/authoring/large_realm.dart";
import "package:widgetbook_workspace/data/authoring/showcase.dart";

/// The publication states the Realm reports for the showcase content, by
/// the name a story knob shows them under.
///
/// Each is what the realm holds, the review it offers and how it answers when
/// the user publishes.
Map<String, List<Trait>> get storyPublications => {
  "Ready": [showcaseRealm(), _PublishingLive(_ready())],
  "Still comparing": [
    showcaseRealm(),
    _PublishingLive(_ready(), comparesFor: const Duration(seconds: 6)),
  ],
  "Everything published": [
    showcaseRealm(),
    publication(
      _available(
        skir.PublicationStatus.wrapCurrent(
          skir.PublicationStatus_Current(
            selected: _selected,
            notices: const [],
          ),
        ),
      ),
    ),
  ],
  "Nothing published yet": [
    showcaseRealm(),
    publication(
      _available(
        skir.PublicationStatus.wrapEmpty(
          skir.PublicationStatus_Empty(notices: const []),
        ),
      ),
    ),
  ],
  "Warnings": [
    showcaseRealm(),
    _PublishingLive(
      _ready(
        notices: [
          _warning("page:market", "Nobody can reach this page yet"),
          _warning("page:arrival", "The captain has no name"),
          _warning("page:arrival", "The harbour has no sound"),
        ],
      ),
    ),
  ],
  "Large review": [
    realmServing(largeRealm.document),
    _PublishingLive(
      _ready(
        delta: skir.PublicationDelta(
          first: largeRealm.changes.first,
          additional: largeRealm.changes.skip(1),
        ),
        notices: [
          _warning("dialogue:21", "No player can reach this dialogue"),
          _warning("task:43", "Nothing ever completes this task"),
          _warning("character:128", "Two characters stand in the same place"),
          _warning("dialogue:201", "The speaker does not exist any more"),
        ],
      ),
    ),
  ],
  "Blocked": [
    showcaseRealm(),
    publication(
      _available(
        skir.PublicationStatus.wrapBlocked(
          skir.PublicationStatus_Blocked(
            baseline: skir.PublicationBaseline.wrapSelected(_selected),
            blockers: skir.PublicationBlockers(
              first: skir.PublicationBlocker(details: _problem),
              additional: const [],
            ),
            notices: const [],
            confirmedChanges: _delta.additional,
            pendingRoots: [_root("page:arrival")],
          ),
        ),
      ),
    ),
  ],
  "Publishing": [
    showcaseRealm(),
    publication(
      _available(_publishing(skir.PublicationActivationPhase.activating)),
    ),
  ],
  "No answer": [
    showcaseRealm(),
    publication(const PublicationObservation.unanswered()),
  ],
  "Unavailable": [
    showcaseRealm(),
    publication(
      _available(
        skir.PublicationStatus.createUnavailable(
          baseline: skir.PublicationBaseline.initial,
          failure: skir.PublicationFailure.wrapEvaluationInterrupted(
            "The check stopped",
          ),
          findings: const [],
        ),
      ),
    ),
  ],
  "Reply lost": [
    showcaseRealm(),
    publication(_available(_ready()), reply: PublishReply.lost),
  ],
};

final _selected = skir.PublicationId(value: "selected");

PublicationObservation _available(skir.PublicationStatus status) =>
    PublicationObservation.available(
      skir.PublicationView(
        id: skir.PublicationViewId(value: "story"),
        status: status,
      ),
    );

skir.CompilationRoot _root(String resource) => skir.CompilationRoot(
  projection: skir.CompilationProjectionId(value: "typewriter.resource-graph"),
  resource: skir.ResourceId(value: resource),
);

/// The showcase realm as it went out the last time, before today's work.
final _earlier = realmDocument(
  books: [
    showcaseBook.copyWith(title: "The Village", color: const Color(0xff607d8b)),
  ],
  pages: [
    Page(
      pageId: showcasePage.pageId,
      bookId: showcaseBook.bookId,
      name: "The first evening",
      chapter: "act1",
    ),
    Page(
      pageId: skir.ResourceId(value: "page:market"),
      bookId: showcaseBook.bookId,
      name: "Market",
      chapter: "act2",
    ),
    Page(
      pageId: skir.ResourceId(value: "page:finale"),
      bookId: showcaseBook.bookId,
      name: "Finale",
      chapter: "act2",
    ),
  ],
);

skir.PublicationChange _updated(skir.ResourceId resource) =>
    skir.PublicationChange.wrapRootUpdated(
      skir.PublishedRoot(
        root: _root(resource.value),
        record: _earlier.resource(resource)!,
      ),
    );

final _delta = skir.PublicationDelta(
  first: _updated(showcasePage.pageId),
  additional: [
    _updated(skir.ResourceId(value: "page:market")),
    _updated(showcaseBook.bookId),
    skir.PublicationChange.wrapRootAdded(_root("page:prologue")),
  ],
);

skir.PublicationStatus _ready({
  List<skir.PublicationNotice> notices = const [],
  skir.PublicationDelta? delta,
}) => skir.PublicationStatus.wrapReady(
  skir.PublicationStatus_Ready(
    candidate: skir.PublicationCandidateId(value: "reviewed"),
    baseline: skir.PublicationBaseline.wrapSelected(_selected),
    changes: delta ?? _delta,
    notices: notices,
  ),
);

/// A realm that takes the time a real one does: it offers [review], after
/// comparing for [comparesFor], and publishing it takes a few seconds.
class _PublishingLive extends Trait {
  const _PublishingLive(this.review, {this.comparesFor});

  final skir.PublicationStatus review;

  /// How long it still compares. A person who opens the changes then sees them
  /// load, as this does for them.
  final Duration? comparesFor;

  @override
  Slot get slot => const Slot("publication");

  @override
  String get description => "a realm that publishes in its own time";

  @override
  void applyTo(WorldBuilder world) => world.onStart((started) {
    final realm = started.requireRealm;
    final repository = realm.publication;
    final timers = <Timer>[];
    started.addCleanup(() {
      for (final timer in timers) {
        timer.cancel();
      }
    });
    if (comparesFor case final comparesFor?) {
      repository.observe(
        PublicationObservation.fetching(skir.PublicationViewId(value: "story")),
      );
      timers
        ..add(
          Timer(const Duration(milliseconds: 900), () {
            started.container
                .read(realmChangesPopupProvider(realm.scope))
                .openFocused();
          }),
        )
        ..add(Timer(comparesFor, () => repository.observe(_available(review))));
    } else {
      repository.observe(_available(review));
    }
    repository.send = () {
      final published = skir.PublicationId(value: "published");
      final answer =
          Completer<SubmissionResult<skir.PublishAuthoringResponse>>();
      void publishing(skir.PublicationActivationPhase phase) =>
          repository.emit(_publishing(phase), id: "$phase");
      publishing(skir.PublicationActivationPhase.storing);
      timers
        ..add(
          Timer(
            const Duration(milliseconds: 1800),
            () => publishing(skir.PublicationActivationPhase.activating),
          ),
        )
        ..add(
          Timer(const Duration(milliseconds: 3600), () {
            repository.emit(
              skir.PublicationStatus.createCurrent(
                selected: published,
                notices: const [],
              ),
              id: "published",
            );
            answer.complete(
              SubmissionResult.confirmed(
                skir.PublishAuthoringResponse.createActivated(
                  publication: published,
                ),
              ),
            );
          }),
        );
      return answer.future;
    };
  });
}

skir.PublicationStatus _publishing(skir.PublicationActivationPhase phase) =>
    skir.PublicationStatus.wrapPublishing(
      skir.PublicationStatus_Publishing(
        publication: skir.PublicationId(value: "publishing"),
        phase: phase,
        releasing: _delta,
        next: skir.PublicationPendingReview(
          findings: const [],
          confirmedChanges: const [],
          pendingRoots: const [],
          blockers: const [],
          notices: const [],
        ),
      ),
    );

final _problem = skir.PublicationDiagnosticDetails(
  evidence: null,
  id: skir.DiagnosticId(value: "missing_target"),
  origin: skir.RuleOrigin.defaultInstance,
  code: "missing_target",
  message: "Dialogue points to a missing page",
  primary: skir.ValueLocation(
    resource: skir.ResourceId(value: "page:arrival"),
    path: skir.ValuePath(segments: const []),
  ),
  related: const [],
);

skir.PublicationNotice _warning(String resource, String message) =>
    skir.PublicationNotice.wrapWarning(
      skir.PublicationDiagnosticDetails(
        evidence: null,
        id: skir.DiagnosticId(value: "$resource $message"),
        origin: skir.RuleOrigin.defaultInstance,
        code: "review",
        message: message,
        primary: skir.ValueLocation(
          resource: skir.ResourceId(value: resource),
          path: skir.ValuePath(segments: const []),
        ),
        related: const [],
      ),
    );

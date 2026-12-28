import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// What changed in a realm since the players got it, what stands in the way of
/// publishing it, and publishing it.
class RealmChangesView extends HookWidget {
  const RealmChangesView({
    required this.state,
    required this.review,
    required this.view,
    required this.look,
    required this.work,
    required this.openLocation,
    required this.onClose,
    super.key,
  });

  final RealmChangesState state;

  /// What changed, as [state] tells it.
  final RealmReview review;
  final ReviewView view;
  final RealmReviewView look;
  final LocalWorkCommands work;
  final Future<void> Function(skir.ValueLocation) openLocation;
  final VoidCallback onClose;

  static const _small = Size(420, 640);
  static const _large = Size(1180, 860);

  @override
  Widget build(BuildContext context) {
    final publish = useMemoized(ButtonController.new);
    useEffect(() => publish.dispose, [publish]);
    final ready = switch (state.publication) {
      ReadyRealmPublication(:final command) => command,
      _ => null,
    };
    final act = _useCharacter(state.status);
    final button = ready == null
        ? null
        : Button(
            label: "Publish",
            icon: const Icon(Icons.arrow_upward_rounded),
            strength: ButtonStrength.solid,
            busyLabel: "Publishing",
            command: ItemCommands.mainAction,
            controller: publish,
            onPressed: ready.invoke,
          );
    final large = act == null && review.isLarge;
    final size = large ? _large : _small;
    final card = ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: context.isMobile ? double.infinity : size.width,
        maxHeight: size.height,
      ),
      child: large
          ? _LargeReview(
              heading: _heading(context),
              action: button,
              child: RealmReviewBrowser(
                review: review,
                view: view,
                look: look,
                openLocation: openLocation,
                above: _problemsElsewhere(context),
                below: _workElsewhere(context),
              ),
            )
          : _smallReview(context, act: act, button: button),
    );
    return ManagedActionSet(
      shortcuts: [
        if (ready != null)
          ActionShortcut(
            command: ItemCommands.mainAction,
            label: "Publish",
            priority: 100,
            onInvoke: (_) => publish.press(),
          ),
      ],
      // The same card gets smaller once there is less to say.
      child: MediaQuery.disableAnimationsOf(context) || context.isMobile
          ? card
          : AnimatedSize(
              duration: const Duration(milliseconds: 380),
              curve: Curves.easeInOutCubicEmphasized,
              alignment: Alignment.topRight,
              child: card,
            ),
    );
  }

  Widget _smallReview(
    BuildContext context, {
    required TypewriterAct? act,
    required Widget? button,
  }) {
    final all = review.resources;
    Widget resources(String title, bool Function(ReviewedResource) belongs) =>
        ReviewSection<ReviewedResource>(
          title: title,
          items: act != null ? const [] : all.where(belongs).toList(),
          identity: (reviewed) => reviewed.id,
          itemBuilder: (context, reviewed) => ReviewedResourceRow(
            reviewed: reviewed,
            review: review,
            openLocation: openLocation,
          ),
        );
    return ReviewCard(
      heading: PublishingScene(act: act, child: _heading(context)),
      slivers: [
        SliverAnimatedContent(
          child: all.isEmpty && state.publication is CheckingRealmPublication
              ? const _LoadingRows()
              : null,
        ),
        ..._problemsElsewhere(context),
        resources("Fix before you publish", (it) => it.isBroken),
        resources("Look at these", (it) => it.isDoubtful),
        resources("Changed", (it) => it.findings.isEmpty && !it.isBroken),
        ..._workElsewhere(context, publishing: act != null),
      ],
      action: button == null
          ? null
          : Row(
              key: const ValueKey("publish"),
              children: [Expanded(child: button)],
            ),
    );
  }

  /// What is wrong that is not about one resource.
  List<Widget> _problemsElsewhere(BuildContext context) => [
    ReviewSection<RealmChangesIssue>(
      title: "Not saved",
      items: [
        for (final issue in state.issues)
          if (issue is! RealmChangesFinding) issue,
      ],
      identity: (issue) => issue.identity,
      itemBuilder: _unsaved,
    ),
    ReviewSection<RealmChangesFinding>(
      title: "Problems",
      items: [
        for (final issue in state.issues)
          if (issue is RealmChangesFinding && issue.primary == null) issue,
      ],
      identity: (issue) => issue.identity,
      itemBuilder: (context, issue) => ReviewRow(
        icon: Icon(
          Icons.error_outline_rounded,
          color: issue.severity == skir.DiagnosticSeverity.error
              ? context.colors.danger
              : context.colors.warning,
        ),
        title: issue.message,
      ),
    ),
  ];

  /// What else goes out or stays behind.
  List<Widget> _workElsewhere(
    BuildContext context, {
    bool publishing = false,
  }) => [
    ReviewSection<skir.PublicationChange>(
      title: "The server",
      items: [
        if (!publishing)
          for (final change in state.changes)
            if (change == skir.PublicationChange.requirementsChanged) change,
      ],
      identity: (change) => change,
      itemBuilder: (context, _) => ReviewRow(
        icon: Icon(
          Icons.memory_rounded,
          color: context.colors.contentSecondary,
        ),
        title: "What the server needs changed",
      ),
    ),
    ReviewSection<WorkEntryState>(
      title: "Not saved yet",
      items: [
        for (final entry in state.localWork)
          if (!entry.needsAttention && !entry.needsInput) entry,
      ],
      identity: (entry) => entry.id,
      itemBuilder: (context, entry) => _unsavedEntry(entry),
    ),
  ];

  /// It types the new version for as long as publishing takes, and celebrates
  /// once the players have it. Before anything is published nobody is there.
  static TypewriterAct? _useCharacter(RealmChangesStatus? status) {
    final went = useRef(false);
    if (status is PublishingRealmChanges) {
      went.value = true;
      return TypewriterAct.loading;
    }
    if (status == null || status is QuietRealmChanges) {
      return went.value
          ? (status == null ? TypewriterAct.loading : TypewriterAct.succeeded)
          : null;
    }
    went.value = false;
    return null;
  }

  ReviewHeading _heading(BuildContext context) {
    final status = state.status ?? const RealmChangesStatus.quiet();
    final (title, detail) = switch (status) {
      UnsavedRealmChanges(count: 1) => (
        "One thing is not saved",
        "The rest of your work is safe.",
      ),
      UnsavedRealmChanges(:final count) => (
        "$count things are not saved",
        "The rest of your work is safe.",
      ),
      ProblemRealmChanges(count: 1) => (
        "Fix one problem to publish",
        "Players keep the version they have.",
      ),
      ProblemRealmChanges(:final count) => (
        "Fix $count problems to publish",
        "Players keep the version they have.",
      ),
      PublishingRealmChanges() => (
        "Publishing",
        switch (state.publication) {
          PublishingRealmPublication(:final data)
              when data.phase == skir.PublicationActivationPhase.storing =>
            "Getting the new version ready.",
          PublishingRealmPublication() => "Bringing it to the players.",
          _ => "Waiting for the realm.",
        },
      ),
      ReadyRealmChanges(:final count) => (
        "$count ${count == 1 ? "change" : "changes"} ready to publish",
        review.isLarge
            ? _reach(review.reach)
            : "Players see ${count == 1 ? "it" : "them"} once you publish.",
      ),
      StuckRealmChanges() => switch (state.publication) {
        UncertainRealmPublication(:final message) => (
          "Nobody knows whether this was published",
          message,
        ),
        UnavailableRealmPublication(:final message) => (
          "Your changes cannot be checked",
          message,
        ),
        _ => ("Publishing is blocked", "Players keep the version they have."),
      },
      QuietRealmChanges() => switch (state.publication) {
        CheckingRealmPublication() => (
          "Checking your changes",
          "Everything you did is saved.",
        ),
        EmptyRealmPublication() => (
          "Nothing to publish yet",
          "Make something first, then come back here.",
        ),
        _ => ("Everything is published", "Players see the version you see."),
      },
    };
    final checking =
        status is QuietRealmChanges &&
        state.publication is CheckingRealmPublication;
    return ReviewHeading(
      icon: checking ? Icons.arrow_upward_rounded : status.icon,
      color: checking ? context.colors.contentSecondary : status.color(context),
      title: title,
      detail: detail,
      working: checking || status is PublishingRealmChanges,
    );
  }

  Widget _unsavedEntry(WorkEntryState entry) => UnsavedEntryRow(
    entry: entry,
    work: work,
    onSend: (save) => save(),
    onDiscard: () => work.discard(entry.id),
    onLeave: onClose,
  );

  /// How far the changes go, to see at once that nothing else came along.
  static String _reach(({int books, int pages}) reach) {
    String some(int count, String one) => "$count $one${count == 1 ? "" : "s"}";
    return switch (reach) {
      (books: 0, pages: 0) => "Players see them once you publish.",
      (books: 0, :final pages) => "In ${some(pages, "page")}.",
      (:final books, pages: 0) => "In ${some(books, "book")}.",
      (:final books, :final pages) =>
        "On ${some(pages, "page")} in ${some(books, "book")}.",
    };
  }

  Widget _unsaved(BuildContext context, RealmChangesIssue issue) =>
      switch (issue) {
        RealmChangesWorkIssue(:final entry) => _unsavedEntry(entry),
        RealmChangesSubmissionIssue(:final submission) => UnsavedSubmissionRow(
          submission: submission,
          onSend: () => work.retrySubmission(submission.id),
          onDismiss: () => work.dismiss(submission.id),
        ),
        RealmChangesFinding() => const SizedBox.shrink(),
      };
}

/// The heading with the action beside it, and the review in the rest. On a
/// phone the action is at the bottom, in reach of a thumb.
class _LargeReview extends StatelessWidget {
  const _LargeReview({
    required this.heading,
    required this.action,
    required this.child,
  });

  final Widget heading;
  final Widget? action;
  final Widget child;

  @override
  Widget build(BuildContext context) => Surface(
    color: context.colors.surfaceRaised,
    foreground: context.colors.contentPrimary,
    secondaryForeground: context.colors.contentSecondary,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            context.spacing.space4,
            context.spacing.space4,
            context.spacing.space4,
            context.spacing.space2,
          ),
          child: Row(
            spacing: context.spacing.space3,
            children: [
              Expanded(child: heading),
              if (!context.isMobile) ?action,
            ],
          ),
        ),
        Expanded(child: child),
        if (action case final action? when context.isMobile)
          Padding(
            padding: EdgeInsets.all(context.spacing.space4),
            child: action,
          ),
      ],
    ),
  );
}

/// The typewriter beside what it is doing. Without an [act] nobody is there.
class PublishingScene extends StatelessWidget {
  const PublishingScene({required this.act, required this.child, super.key});

  final TypewriterAct? act;
  final Widget child;

  static const _height = 88.0;

  @override
  Widget build(BuildContext context) {
    final act = this.act;
    return Row(
      children: [
        Expanded(child: child),
        ElasticMessageSwitcher(
          child: act == null
              ? null
              : SizedBox(
                  height: _height,
                  child: TypewriterCharacter(doing: act),
                ),
        ),
      ],
    );
  }
}

/// The shape of a few changes, while the realm still compares.
class _LoadingRows extends StatelessWidget {
  const _LoadingRows();

  @override
  Widget build(BuildContext context) => Shimmer(
    label: "changes",
    child: Column(
      children: [
        for (final (title, detail) in const [
          ("The arrival", "Title and dialogue"),
          ("A market at night", "Dialogue"),
          ("Finale", "Something it uses changed"),
        ])
          ReviewRow(
            icon: const Icon(Icons.article_outlined),
            title: title,
            detail: detail,
            trailing: const Text("Changed"),
          ),
      ],
    ),
  );
}

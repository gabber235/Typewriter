import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// What changed in a realm since the players got it, what stands in the way of
/// publishing it, and publishing it.
class RealmChangesView extends HookWidget {
  const RealmChangesView({
    required this.state,
    required this.work,
    required this.document,
    required this.openLocation,
    required this.onClose,
    super.key,
  });

  final RealmChangesState state;
  final LocalWorkCommands work;

  /// The realm as it is now, or null while that still loads.
  final AuthoringDocument? document;
  final Future<void> Function(skir.ValueLocation) openLocation;
  final VoidCallback onClose;

  /// The most resources a person takes in without searching.
  static const _glance = 8;

  @override
  Widget build(BuildContext context) {
    final publish = useMemoized(ButtonController.new);
    useEffect(() => publish.dispose, [publish]);
    final query = useTextEditingController();
    final typed = useValueListenable(query).text.trim().toLowerCase();
    final ready = switch (state.publication) {
      ReadyRealmPublication(:final command) => command,
      _ => null,
    };
    final act = _useCharacter(state.status);
    final unsaved = state.issues.whereNot(
      (issue) => issue is RealmChangesFinding,
    );
    final drafts = state.localWork.whereNot(
      (entry) => entry.needsAttention || entry.needsInput,
    );
    final all = state.resources;
    final shown = act != null
        ? const <ReviewedResource>[]
        : [
            for (final reviewed in all)
              if (typed.isEmpty || _reads(reviewed, typed)) reviewed,
          ];
    bool broken(ReviewedResource it) =>
        it.kind == .waiting ||
        it.findings.any(
          (finding) => finding.severity == skir.DiagnosticSeverity.error,
        );
    bool doubtful(ReviewedResource it) => !broken(it) && it.findings.isNotEmpty;
    Widget resources(String title, bool Function(ReviewedResource) belongs) {
      final items = shown.where(belongs).toList();
      return ReviewSection<ReviewedResource>(
        title: all.length > _glance ? "$title, ${items.length}" : title,
        items: items,
        identity: (reviewed) => reviewed.id,
        itemBuilder: (context, reviewed) => ReviewedResourceRow(
          reviewed: reviewed,
          document: document,
          openLocation: openLocation,
        ),
      );
    }

    final loading =
        all.isEmpty && state.publication is CheckingRealmPublication;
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
      child: ReviewCard(
        heading: _heading(context),
        search: act == null && all.length > _glance
            ? FilterField(controller: query, hint: "Find a change")
            : null,
        slivers: [
          SliverAnimatedContent(
            child: act == null
                ? null
                : Center(
                    child: SizedBox(
                      height: 150,
                      child: TypewriterCharacter(doing: act),
                    ),
                  ),
          ),
          SliverAnimatedContent(child: loading ? const _LoadingRows() : null),
          ReviewSection<RealmChangesIssue>(
            title: "Not saved",
            items: unsaved.toList(),
            identity: (issue) => issue.identity,
            itemBuilder: _unsaved,
          ),
          ReviewSection<RealmChangesFinding>(
            title: "Problems",
            items: [
              for (final issue in state.issues)
                if (issue is RealmChangesFinding && issue.primary == null)
                  issue,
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
          resources("Fix before you publish", broken),
          resources("Look at these", doubtful),
          resources("Changed", (it) => it.findings.isEmpty && !broken(it)),
          ReviewSection<skir.PublicationChange>(
            title: "The server",
            items: [
              if (act == null)
                for (final change in state.changes)
                  if (change == skir.PublicationChange.requirementsChanged)
                    change,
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
          SliverAnimatedContent(
            child: typed.isEmpty || shown.isNotEmpty || act != null
                ? null
                : Padding(
                    padding: EdgeInsets.all(context.spacing.space4),
                    child: Text(
                      "Nothing matches “${query.text.trim()}”",
                      textAlign: TextAlign.center,
                      style: context.theme.textTheme.bodySmall?.copyWith(
                        color: context.colors.contentSecondary,
                      ),
                    ),
                  ),
          ),
          ReviewSection<WorkEntryState>(
            title: "Not saved yet",
            items: drafts.toList(),
            identity: (entry) => entry.id,
            itemBuilder: (context, entry) => _unsavedEntry(entry),
          ),
        ],
        action: ready == null
            ? null
            : Row(
                key: const ValueKey("publish"),
                children: [
                  Expanded(
                    child: Button(
                      label: "Publish",
                      icon: const Icon(Icons.arrow_upward_rounded),
                      strength: ButtonStrength.solid,
                      busyLabel: "Publishing",
                      command: ItemCommands.mainAction,
                      controller: publish,
                      onPressed: ready.invoke,
                    ),
                  ),
                ],
              ),
      ),
    );
  }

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

  bool _reads(ReviewedResource reviewed, String typed) {
    final document = this.document;
    if (document == null) return true;
    final published = reviewed.published?.record;
    final appearance =
        resourceAppearanceIn(document.catalog, document, reviewed.id) ??
        (published == null ? null : document.catalog.appearanceOf(published));
    return [
      ?appearance?.label,
      for (final finding in reviewed.findings) finding.message,
    ].any((text) => text.toLowerCase().contains(typed));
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
        "Players see ${count == 1 ? "it" : "them"} once you publish.",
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

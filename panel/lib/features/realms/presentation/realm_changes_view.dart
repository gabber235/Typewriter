import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// What changed in a realm since the players got it, what stands in the way of
/// publishing it, and publishing it.
class RealmChangesView extends HookWidget {
  const RealmChangesView({
    required this.state,
    required this.work,
    required this.appearanceOf,
    required this.removedAppearanceOf,
    required this.openLocation,
    required this.onClose,
    super.key,
  });

  final RealmChangesState state;
  final LocalWorkCommands work;

  /// Null while the content still loads, or when it no longer has the resource.
  final skir.ResourceAppearance? Function(skir.ResourceId) appearanceOf;

  /// How a removed root looked when it was published, since saved content no
  /// longer holds it.
  final skir.ResourceAppearance? Function(skir.PublishedRoot)
  removedAppearanceOf;
  final Future<void> Function(skir.ValueLocation) openLocation;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final publish = useMemoized(ButtonController.new);
    useEffect(() => publish.dispose, [publish]);
    final ready = switch (state.publication) {
      ReadyRealmPublication(:final command) => command,
      _ => null,
    };
    final unsaved = state.issues.whereNot(
      (issue) => issue is RealmChangesFinding,
    );
    final drafts = state.localWork.whereNot(
      (entry) => entry.needsAttention || entry.needsInput,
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
      child: ReviewCard(
        heading: _heading(context),
        slivers: [
          ReviewSection<RealmChangesIssue>(
            title: "Not saved",
            items: unsaved.toList(),
            identity: (issue) => issue.identity,
            itemBuilder: _unsaved,
          ),
          ReviewSection<RealmChangesIssue>(
            title: "Problems",
            items: state.issues.whereType<RealmChangesFinding>().toList(),
            identity: (issue) => issue.identity,
            itemBuilder: _problem,
          ),
          ReviewSection<skir.PublicationChange>(
            title: "Changed since you last published",
            items: state.changes,
            identity: (change) => change,
            itemBuilder: _change,
          ),
          ReviewSection<skir.CompilationRoot>(
            title: "Waits for a fix",
            items: state.pendingRoots,
            identity: (root) => root,
            itemBuilder: (context, root) =>
                _resource(context, root.resource, null),
          ),
          ReviewSection<WorkEntryState>(
            title: "Not saved yet",
            items: drafts.toList(),
            identity: (entry) => entry.id,
            itemBuilder: (context, entry) =>
                UnsavedEntryRow(entry: entry, work: work, onLeave: onClose),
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

  Widget _unsaved(BuildContext context, RealmChangesIssue issue) =>
      switch (issue) {
        RealmChangesWorkIssue(:final entry) => UnsavedEntryRow(
          entry: entry,
          work: work,
          onLeave: onClose,
        ),
        RealmChangesSubmissionIssue(:final submission) => UnsavedSubmissionRow(
          submission: submission,
          work: work,
        ),
        RealmChangesFinding() => const SizedBox.shrink(),
      };

  Widget _problem(BuildContext context, RealmChangesIssue issue) {
    final primary = issue.primary;
    final (icon, color) = switch (issue.severity) {
      skir.DiagnosticSeverity.error => (
        Icons.error_outline_rounded,
        context.colors.danger,
      ),
      skir.DiagnosticSeverity.warning => (
        Icons.warning_amber_rounded,
        context.colors.warning,
      ),
      _ => (Icons.info_outline_rounded, context.colors.contentSecondary),
    };
    return ReviewRow(
      icon: Icon(icon, color: color),
      title: issue.message,
      detail: primary == null
          ? issue.provenance
          : "${_label(primary.resource)}, ${primary.path.issueLabel}",
      trailing: primary == null ? null : const _Leads(),
      onPressed: primary == null ? null : () => openLocation(primary),
      below: issue.related.isEmpty
          ? null
          : Wrap(
              children: [
                for (final location in issue.related)
                  Button(
                    label: "Also in ${_label(location.resource)}",
                    strength: ButtonStrength.plain,
                    size: ButtonSize.small,
                    onPressed: () => openLocation(location),
                  ),
              ],
            ),
    );
  }

  Widget _change(BuildContext context, skir.PublicationChange change) =>
      switch (change) {
        skir.PublicationChange_rootAddedWrapper(:final value) => _resource(
          context,
          value.resource,
          _Kind("New", context.colors.contentSuccess),
        ),
        skir.PublicationChange_rootUpdatedWrapper(:final value) => _resource(
          context,
          value.resource,
          _Kind("Changed", context.colors.contentSecondary),
        ),
        skir.PublicationChange_rootRemovedWrapper(:final value) => ReviewRow(
          icon: _icon(context, removedAppearanceOf(value)),
          title: removedAppearanceOf(value)?.label ?? _loading,
          trailing: _Kind("Removed", context.colors.contentDanger),
        ),
        skir.PublicationChange.requirementsChanged => ReviewRow(
          icon: Icon(
            Icons.memory_rounded,
            color: context.colors.contentSecondary,
          ),
          title: "What the server needs",
          trailing: _Kind("Changed", context.colors.contentSecondary),
        ),
        _ => ReviewRow(
          icon: Icon(
            Icons.help_outline_rounded,
            color: context.colors.contentSecondary,
          ),
          title: "A change this panel does not know",
        ),
      };

  Widget _resource(
    BuildContext context,
    skir.ResourceId resource,
    Widget? trailing,
  ) => ReviewRow(
    icon: _icon(context, appearanceOf(resource)),
    title: _label(resource),
    trailing: trailing ?? const _Leads(),
    onPressed: () => openLocation(
      skir.ValueLocation(
        resource: resource,
        path: skir.ValuePath(segments: const []),
      ),
    ),
  );

  static const _loading = "Loading";

  String _label(skir.ResourceId resource) =>
      appearanceOf(resource)?.label ?? "Removed resource";

  Widget _icon(BuildContext context, skir.ResourceAppearance? appearance) =>
      ResourceIcon(
        icon: appearance?.icon,
        color: context.colors.contentSecondary,
      );
}

/// What happened to a resource, in one word.
class _Kind extends StatelessWidget {
  const _Kind(this.word, this.color);

  final String word;
  final Color color;

  @override
  Widget build(BuildContext context) => Text(
    word,
    style: context.theme.textTheme.labelMedium?.copyWith(color: color),
  );
}

/// Shows that a line opens the place it is about.
class _Leads extends StatelessWidget {
  const _Leads();

  @override
  Widget build(BuildContext context) => Icon(
    Icons.chevron_right_rounded,
    size: 20,
    color: context.colors.contentSecondary,
  );
}

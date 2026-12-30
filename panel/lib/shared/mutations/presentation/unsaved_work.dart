import "package:typewriter_panel/typewriter_panel.dart";

/// What of the work of a person still needs them.
extension WorkNeedingCare on LocalWorkState {
  /// Requests that failed on their own. A draft tells about its own request.
  List<LocalWorkSubmissionState> get submissionsNeedingCare {
    final carried = {for (final entry in entries.values) entry.submission};
    return [
      for (final submission in submissions)
        if (submission.needsCare && !carried.contains(submission.id))
          submission,
    ];
  }
}

extension EntryNeedingCare on WorkEntryState {
  /// Whether saving it as it is would work.
  bool get takesSave => canSave && !needsInput && !canRetry;

  bool get needsCare =>
      needsAttention ||
      needsInput ||
      (hasWork && !saving && destination != LocalWorkDestinationState.current);
}

extension SubmissionNeedingCare on LocalWorkSubmissionState {
  bool get needsCare =>
      integrationFailed ||
      result == LocalWorkSubmissionResult.uncertain ||
      result == LocalWorkSubmissionResult.rejected ||
      result == LocalWorkSubmissionResult.notSubmitted;
}

/// Tells a person in the app bar that some of their work is not saved yet, on
/// pages outside a realm. With everything saved there is nothing to see.
class UnsavedWorkButton extends ConsumerWidget {
  const UnsavedWorkButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => UnsavedWorkStatus(
    state: ref.watch(localWorkProvider),
    work: ref.read(localWorkControllerProvider),
  );
}

/// [UnsavedWorkButton] for work that lives in a session of its own.
///
/// Work that is saved from here stays until the answer is in, so a person sees
/// it happen, and the card only leaves once it told that all of it is saved.
class UnsavedWorkStatus extends HookWidget {
  const UnsavedWorkStatus({required this.state, required this.work, super.key});

  final LocalWorkState state;
  final LocalWorkCommands work;

  /// Long enough to read that everything is saved, after the second in which
  /// the words arrive.
  static const _tellsFor = Duration(milliseconds: 2600);

  @override
  Widget build(BuildContext context) {
    final popup = useMemoized(AnchoredPopupController.new);
    useEffect(() => popup.dispose, [popup]);
    final sending = useState(const <Object>{});
    final savedLast = useRef(false);
    final tells = useState(false);

    Future<void> send(Object id, Future<void> Function() save) async {
      savedLast.value = true;
      sending.value = {...sending.value, id};
      try {
        await save();
      } finally {
        if (context.mounted) sending.value = {...sending.value}..remove(id);
      }
    }

    void drop(VoidCallback drop) {
      savedLast.value = false;
      drop();
    }

    final entries = [
      for (final entry in state.entries.values)
        if (entry.needsCare || sending.value.contains(entry.id)) entry,
    ];
    final needing = state.submissionsNeedingCare;
    final submissions = [
      for (final submission in state.submissions)
        if (needing.contains(submission) ||
            submission.sending && sending.value.contains(submission.id))
          submission,
    ];
    final count = entries.length + submissions.length;
    final lost =
        submissions.isNotEmpty || entries.any((entry) => entry.needsAttention);
    final saving =
        count > 0 &&
        entries.every((entry) => sending.value.contains(entry.id)) &&
        submissions.every((it) => sending.value.contains(it.id));
    useEffect(() {
      if (count > 0) return null;
      // The last of it is gone, and with it what the card was about.
      if (!savedLast.value) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (context.mounted) popup.close();
        });
        return null;
      }
      savedLast.value = false;
      tells.value = true;
      final told = Timer(_tellsFor, () {
        popup.close();
        tells.value = false;
      });
      return () {
        told.cancel();
        if (context.mounted) tells.value = false;
      };
    }, [count == 0]);

    final (:icon, :color) = tells.value
        ? (icon: Icons.check_rounded, color: context.colors.online)
        : lost
        ? (icon: Icons.cloud_off_rounded, color: context.colors.danger)
        : (icon: Icons.edit_outlined, color: context.colors.warning);
    Widget trigger() => ElasticSwitcher(
      child: count == 0 && !tells.value
          ? null
          : StatusButton(
              key: const ValueKey("unsaved"),
              icon: icon,
              label: tells.value
                  ? "Saved"
                  : lost
                  ? "$count not saved"
                  : "$count ${count == 1 ? "draft" : "drafts"}",
              color: color,
              onPressed: popup.openFocused,
            ),
    );
    final savable = [
      for (final entry in entries)
        if (entry.takesSave) entry,
    ];
    final discardable = [
      for (final entry in entries)
        if (entry.canDiscard && !entry.saving) entry,
    ];
    final dismissible = [
      for (final submission in submissions)
        if (!submission.sending) submission,
    ];
    final clearable = discardable.length + dismissible.length;
    void clear() => drop(() {
      for (final entry in discardable) {
        work.discard(entry.id);
      }
      for (final submission in dismissible) {
        work.dismiss(submission.id);
      }
    });
    Widget card(BuildContext context, VoidCallback close) => ReviewCard(
      heading: ReviewHeading(
        icon: icon,
        color: color,
        working: saving,
        title: switch ((lost, count)) {
          (_, 0) => "Everything is saved",
          _ when saving => "Saving",
          (true, 1) => "One change is not saved",
          (true, _) => "$count changes are not saved",
          (false, 1) => "You left a draft open",
          (false, _) => "You left $count drafts open",
        },
        detail: count == 0
            ? "There is nothing left to do here."
            : lost
            ? "Nothing is lost while this tab is open."
            : "Nobody else sees them until you save.",
      ),
      action: savable.length < 2 && clearable < 2
          ? null
          : Row(
              key: const ValueKey("all of it"),
              mainAxisAlignment: savable.length > 1 && clearable > 1
                  ? MainAxisAlignment.spaceBetween
                  : MainAxisAlignment.center,
              spacing: context.spacing.space2,
              children: [
                if (clearable > 1)
                  Flexible(
                    child: Button(
                      label: "Clear all",
                      icon: const Icon(Icons.clear_all_rounded),
                      color: discardable.isEmpty ? null : context.colors.danger,
                      hold: _holdToClear(discardable.length),
                      onPressed: clear,
                    ),
                  ),
                if (savable.length > 1)
                  Button(
                    label: "Save all ${savable.length}",
                    icon: const Icon(Icons.save_outlined),
                    strength: ButtonStrength.solid,
                    busyLabel: "Saving",
                    command: ItemCommands.mainAction,
                    onPressed: () => [
                      for (final entry in savable)
                        send(entry.id, () => work.save(entry.id)),
                    ].wait,
                  ),
              ],
            ),
      slivers: [
        AnimatedSliverList<WorkEntryState>(
          items: entries,
          identity: (entry) => entry.id,
          itemBuilder: (context, entry) => UnsavedEntryRow(
            entry: entry,
            work: work,
            onSend: (save) => send(entry.id, save),
            onDiscard: () => drop(() => work.discard(entry.id)),
            onLeave: close,
          ),
        ),
        AnimatedSliverList<LocalWorkSubmissionState>(
          items: submissions,
          identity: (submission) => submission.id,
          itemBuilder: (context, submission) => UnsavedSubmissionRow(
            submission: submission,
            onSend: () =>
                send(submission.id, () => work.retrySubmission(submission.id)),
            onDismiss: () => drop(() => work.dismiss(submission.id)),
          ),
        ),
        SliverGap(context.spacing.space2),
      ],
    );
    return SheetOnPhone(
      controller: popup,
      content: card,
      trigger: trigger(),
      popup: AnchoredPopup(
        controller: popup,
        previews: false,
        targetAnchor: Alignment.bottomRight,
        popupAnchor: Alignment.topRight,
        offset: Offset(0, context.spacing.space2),
        maxHeight: min(MediaQuery.sizeOf(context).height * .75, 580),
        builder: (context, _) => trigger(),
        popupBuilder: card,
      ),
    );
  }
}

/// What clearing the list costs. Drafts are the work of a person, the rest only
/// reminds them.
ButtonHold _holdToClear(int drafts) => switch (drafts) {
  0 => const ButtonHold.light(
    "Nothing here is tried again, and you are not reminded of it.",
  ),
  1 => const ButtonHold.heavy("One draft is gone for good."),
  _ => ButtonHold.heavy("$drafts drafts are gone for good."),
};

/// What can be done about one row. Both places are always there, so the same
/// button of every row stands in one line.
class _RowActions extends StatelessWidget {
  const _RowActions({this.main, this.remove});

  final Widget? main;
  final Widget? remove;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    spacing: context.spacing.space1,
    children: [
      for (final action in [main, remove])
        SizedBox.square(dimension: ButtonSize.small.height, child: action),
    ],
  );
}

/// Saves something, or tries that again.
class _SendButton extends HookWidget {
  const _SendButton({
    required this.again,
    required this.sending,
    required this.onSend,
  });

  /// Whether it went wrong before.
  final bool again;
  final bool sending;
  final Future<void> Function() onSend;

  @override
  Widget build(BuildContext context) {
    // It keeps its face for as long as it runs.
    final face = useRef(again);
    if (!sending) face.value = again;
    return Button.icon(
      label: face.value ? "Try again" : "Save",
      icon: Icon(face.value ? Icons.refresh_rounded : Icons.save_outlined),
      size: ButtonSize.small,
      strength: ButtonStrength.soft,
      working: sending,
      onPressed: onSend,
    );
  }
}

/// A draft that is not saved. The buttons beside it save it or throw it away,
/// and it opens to everything else that is known about it.
class UnsavedEntryRow extends StatelessWidget {
  const UnsavedEntryRow({
    required this.entry,
    required this.work,
    required this.onSend,
    required this.onDiscard,
    required this.onLeave,
    super.key,
  });

  final WorkEntryState entry;
  final LocalWorkCommands work;

  /// Runs what saves the draft, while the row stays.
  final Future<void> Function(Future<void> Function() save) onSend;
  final VoidCallback onDiscard;

  /// Closes what this is in, before the draft opens in its own place.
  final VoidCallback onLeave;

  @override
  Widget build(BuildContext context) {
    final elsewhere = entry.destination == LocalWorkDestinationState.available;
    Future<void> open() async {
      onLeave();
      await work.open(entry.id);
    }

    final goes = elsewhere
        ? open
        : entry.canReview
        ? () => _review(context)
        : null;
    return ReviewRow(
      icon: Icon(
        entry.needsAttention ? Icons.cloud_off_rounded : Icons.edit_outlined,
        color: entry.needsAttention
            ? context.colors.danger
            : context.colors.warning,
      ),
      title: entry.label,
      detail: entry.phase,
      action: _RowActions(
        main: !entry.canRetry && !entry.takesSave && !entry.saving
            ? null
            : _SendButton(
                again: entry.canRetry,
                sending: entry.saving,
                onSend: () => onSend(
                  // Trying again also saves what changed since.
                  () => entry.canRetry
                      ? work.retry(entry.id)
                      : work.save(entry.id),
                ),
              ),
        remove: !entry.canDiscard
            ? null
            : Button.icon(
                label: "Discard",
                icon: const Icon(Icons.delete_outline_rounded),
                size: ButtonSize.small,
                color: context.colors.danger,
                hold: const ButtonHold.light("This draft is gone for good."),
                onPressed: onDiscard,
              ),
      ),
      onPressed: goes,
      unfolds: entry.details.isEmpty
          ? null
          : _Report(
              facts: entry.details,
              actions: [
                if (goes != null)
                  Button(
                    label: elsewhere ? "Open" : "Look at it",
                    icon: Icon(
                      elsewhere
                          ? Icons.arrow_outward_rounded
                          : Icons.visibility_outlined,
                    ),
                    size: ButtonSize.small,
                    onPressed: goes,
                  ),
                Button(
                  label: "Copy report",
                  doneLabel: "Copied",
                  icon: const Icon(Icons.copy_outlined),
                  size: ButtonSize.small,
                  onPressed: () =>
                      Clipboard.setData(ClipboardData(text: entry.report)),
                ),
              ],
            ),
    );
  }

  Future<void> _review(BuildContext context) async {
    final review = work.review(entry.id);
    if (review == null) return;
    try {
      await showAdvancedDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(entry.label),
          content: SizedBox(
            width: 560,
            child: SingleChildScrollView(child: review.content.body),
          ),
          actions: [
            Button(
              label: "Close",
              strength: ButtonStrength.plain,
              onPressed: () => Navigator.pop(context),
            ),
          ],
        ),
      );
    } finally {
      review.release();
    }
  }
}

/// A change that never reached the server, or of which nobody knows whether it
/// did.
class UnsavedSubmissionRow extends StatelessWidget {
  const UnsavedSubmissionRow({
    required this.submission,
    required this.onSend,
    required this.onDismiss,
    super.key,
  });

  final LocalWorkSubmissionState submission;
  final Future<void> Function() onSend;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final again =
        submission.sending ||
        submission.integrationFailed ||
        submission.canReplay;
    return ReviewRow(
      icon: Icon(
        submission.result == LocalWorkSubmissionResult.uncertain
            ? Icons.help_outline_rounded
            : Icons.cloud_off_rounded,
        color: context.colors.danger,
      ),
      title: submission.label,
      detail: submission.sending
          ? "Trying again"
          : submission.integrationFailed
          ? "Saved, but this page still shows the old version."
          : switch (submission.result) {
              LocalWorkSubmissionResult.uncertain when submission.canReplay =>
                "No answer came, so it may have worked. Trying again is safe.",
              LocalWorkSubmissionResult.uncertain =>
                "No answer came, so it may have worked. "
                    "${submission.check ?? "Check it before you do it again."}",
              LocalWorkSubmissionResult.rejected =>
                submission.message ?? "This was refused",
              _ => submission.message ?? "This was not sent",
            },
      action: _RowActions(
        main: again
            ? _SendButton(
                again: true,
                sending: submission.sending,
                onSend: onSend,
              )
            : null,
        remove: submission.sending
            ? null
            : Button.icon(
                label: "Dismiss",
                icon: const Icon(Icons.close_rounded),
                size: ButtonSize.small,
                hold: !submission.mayBeLost
                    ? null
                    : ButtonHold.light(
                        submission.canReplay
                            ? "This is not tried again."
                            : "You are not reminded of this again.",
                      ),
                onPressed: onDismiss,
              ),
      ),
    );
  }
}

/// What is known about a draft, for a person who wants to understand what went
/// wrong or asks for help.
class _Report extends StatelessWidget {
  const _Report({required this.facts, required this.actions});

  final List<WorkFact> facts;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final space = context.spacing;
    final style = context.theme.textTheme.bodySmall;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.colors.contentPrimary.withValues(alpha: 0.05),
        borderRadius: context.shapes.mediumBorderRadius,
      ),
      child: Padding(
        padding: EdgeInsets.all(space.space3),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: space.space3,
          children: [
            Table(
              columnWidths: const {
                0: IntrinsicColumnWidth(),
                1: FlexColumnWidth(),
              },
              children: [
                for (final (index, fact) in facts.indexed)
                  TableRow(
                    children: [
                      for (final (text, color) in [
                        (fact.label, context.colors.contentSecondary),
                        (fact.value, context.colors.contentPrimary),
                      ])
                        Padding(
                          padding: EdgeInsets.only(
                            top: index == 0 ? 0 : space.space1,
                            right: text == fact.label ? space.space4 : 0,
                          ),
                          child: SelectableText(
                            text,
                            style: style?.copyWith(color: color),
                          ),
                        ),
                    ],
                  ),
              ],
            ),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: space.space1,
              runSpacing: space.space1,
              children: actions,
            ),
          ],
        ),
      ),
    );
  }
}

extension on WorkEntryState {
  static const _longest = 4096;
  static const _longestValue = 512;

  /// The problem in text, short enough for a chat message.
  String get report {
    final text = StringBuffer()
      ..writeln("Typewriter problem report")
      ..writeln()
      ..writeln("Resource: ${_short(label)}")
      ..writeln("Summary: ${_short(phase)}")
      ..writeln()
      ..writeln("Details:");
    for (final fact in details) {
      final line = "${_short(fact.label)}: ${_short(fact.value)}";
      if (text.length + line.length + 1 > _longest) break;
      text.writeln(line);
    }
    return text.toString().trimRight();
  }

  static String _short(String value) {
    final line = value.replaceAll(RegExp(r"\s+"), " ").trim();
    return line.length <= _longestValue
        ? line
        : "${line.substring(0, _longestValue)}…";
  }
}

import "package:typewriter_panel/typewriter_panel.dart";

/// What of the work of a person still needs them.
extension WorkNeedingCare on LocalWorkState {
  /// Work that did not get saved, and drafts a person left somewhere else.
  List<WorkEntryState> get entriesNeedingCare => [
    for (final entry in entries.values)
      if (entry.needsCare) entry,
  ];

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
class UnsavedWorkStatus extends HookWidget {
  const UnsavedWorkStatus({required this.state, required this.work, super.key});

  final LocalWorkState state;
  final LocalWorkCommands work;

  @override
  Widget build(BuildContext context) {
    final popup = useMemoized(AnchoredPopupController.new);
    useEffect(() => popup.dispose, [popup]);
    final entries = state.entriesNeedingCare;
    final submissions = state.submissionsNeedingCare;
    final count = entries.length + submissions.length;
    final lost =
        submissions.isNotEmpty || entries.any((entry) => entry.needsAttention);
    useEffect(() {
      if (count > 0) return null;
      // The last of it is gone, and with it what the card was about.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) popup.close();
      });
      return null;
    }, [count == 0]);

    Widget trigger() => ElasticSwitcher(
      child: count == 0
          ? null
          : StatusButton(
              key: const ValueKey("unsaved"),
              icon: lost ? Icons.cloud_off_rounded : Icons.edit_outlined,
              label: lost
                  ? "$count not saved"
                  : "$count ${count == 1 ? "draft" : "drafts"}",
              color: lost ? context.colors.danger : context.colors.warning,
              onPressed: popup.openFocused,
            ),
    );
    Widget card(BuildContext context, VoidCallback close) => ReviewCard(
      heading: ReviewHeading(
        icon: lost ? Icons.cloud_off_rounded : Icons.edit_outlined,
        color: lost ? context.colors.danger : context.colors.warning,
        title: lost ? "Some work is not saved" : "Drafts you left open",
        detail: "It stays here until you save or discard it.",
      ),
      slivers: [
        AnimatedSliverList<WorkEntryState>(
          items: entries,
          identity: (entry) => entry.id,
          itemBuilder: (context, entry) =>
              UnsavedEntryRow(entry: entry, work: work, onLeave: close),
        ),
        AnimatedSliverList<LocalWorkSubmissionState>(
          items: submissions,
          identity: (submission) => submission.id,
          itemBuilder: (context, submission) =>
              UnsavedSubmissionRow(submission: submission, work: work),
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

/// A draft that is not saved, with everything a person can do about it.
class UnsavedEntryRow extends HookWidget {
  const UnsavedEntryRow({
    required this.entry,
    required this.work,
    required this.onLeave,
    super.key,
  });

  final WorkEntryState entry;
  final LocalWorkCommands work;

  /// Closes what this is in, before the draft opens in its own place.
  final VoidCallback onLeave;

  @override
  Widget build(BuildContext context) {
    final open = useState(false);
    final elsewhere = entry.destination == LocalWorkDestinationState.available;
    return ReviewRow(
      icon: Icon(
        entry.needsAttention ? Icons.cloud_off_rounded : Icons.edit_outlined,
        color: entry.needsAttention
            ? context.colors.danger
            : context.colors.warning,
      ),
      title: entry.label,
      detail: entry.phase,
      below: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Actions([
            // Trying again also saves what changed since.
            if (entry.canRetry)
              Button(
                label: "Try again",
                size: ButtonSize.small,
                onPressed: () => work.retry(entry.id),
              )
            else if (entry.canSave)
              Button(
                label: "Save",
                size: ButtonSize.small,
                onPressed: () => work.save(entry.id),
              ),
            if (elsewhere)
              Button(
                label: "Open",
                size: ButtonSize.small,
                onPressed: () async {
                  onLeave();
                  await work.open(entry.id);
                },
              )
            else if (entry.canReview)
              Button(
                label: "Look at it",
                size: ButtonSize.small,
                onPressed: () => _review(context),
              ),
            if (entry.details.isNotEmpty)
              Button(
                label: open.value ? "Hide details" : "Details",
                strength: ButtonStrength.plain,
                size: ButtonSize.small,
                onPressed: () => open.value = !open.value,
              ),
            if (entry.canDiscard)
              Button(
                label: "Discard",
                strength: ButtonStrength.plain,
                size: ButtonSize.small,
                color: context.colors.danger,
                hold: const ButtonHold.light("This draft is gone for good."),
                onPressed: () => work.discard(entry.id),
              ),
          ]),
          ElasticMessageSwitcher(
            child: open.value && entry.details.isNotEmpty
                ? _Facts(entry: entry)
                : null,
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
    required this.work,
    super.key,
  });

  final LocalWorkSubmissionState submission;
  final LocalWorkCommands work;

  @override
  Widget build(BuildContext context) => ReviewRow(
    icon: Icon(
      submission.result == LocalWorkSubmissionResult.uncertain
          ? Icons.help_outline_rounded
          : Icons.cloud_off_rounded,
      color: context.colors.danger,
    ),
    title: submission.label,
    detail: submission.integrationFailed
        ? "Saved, but this page still shows the old version."
        : switch (submission.result) {
            LocalWorkSubmissionResult.uncertain when submission.canReplay =>
              "Nobody knows whether this was saved. Trying again is safe.",
            LocalWorkSubmissionResult.uncertain =>
              "Nobody knows whether this was saved. Check it before you do it "
                  "again.",
            LocalWorkSubmissionResult.rejected =>
              submission.message ?? "This was refused",
            _ => submission.message ?? "This was not sent",
          },
    below: _Actions([
      if (submission.integrationFailed)
        Button(
          label: "Load the new version",
          size: ButtonSize.small,
          onPressed: () => work.retrySubmission(submission.id),
        )
      else if (submission.canReplay)
        Button(
          label: "Try again",
          size: ButtonSize.small,
          onPressed: () => work.retrySubmission(submission.id),
        )
      else if (submission.result != LocalWorkSubmissionResult.uncertain)
        Button(
          label: "Dismiss",
          size: ButtonSize.small,
          onPressed: () => work.dismiss(submission.id),
        ),
    ]),
  );
}

class _Actions extends StatelessWidget {
  const _Actions(this.actions);

  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => actions.isEmpty
      ? const SizedBox.shrink()
      : Padding(
          padding: EdgeInsets.only(top: context.spacing.space2),
          child: Wrap(
            spacing: context.spacing.space1,
            runSpacing: context.spacing.space1,
            children: actions,
          ),
        );
}

/// Everything that is known about a draft, for a person who asks for help.
class _Facts extends StatelessWidget {
  const _Facts({required this.entry});

  final WorkEntryState entry;

  @override
  Widget build(BuildContext context) {
    final texts = context.theme.textTheme;
    return Padding(
      padding: EdgeInsets.only(top: context.spacing.space3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final fact in entry.details) ...[
            Text(
              fact.label,
              style: texts.labelMedium?.copyWith(
                color: context.colors.contentSecondary,
              ),
            ),
            SelectableText(fact.value, style: texts.bodySmall),
            SizedBox(height: context.spacing.space2),
          ],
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

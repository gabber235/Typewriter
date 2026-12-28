import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  const phone = Size(390, 800);
  const failure = "Choose a supported engine target";

  testWidgets("with everything saved there is nothing to see", (tester) async {
    final work = testWorkSession();
    final panel = await tester.pumpPanel(const [], at: unsavedWorkOf(work));

    await work.submit("Save host", SubmissionResult.confirmed(1), id: 1);
    await panel.settle();

    expect(find.byType(StatusButton), findsNothing);
    await tester.pump(savedFeedbackDuration);
  });

  for (final isDark in [false, true]) {
    testWidgets("the button is readable on its ${isDark ? "dark" : "light"} "
        "tint", (tester) async {
      final work = testWorkSession();
      await work.submit<void>(
        "Host configuration",
        const SubmissionResult.rejected(message: failure),
        id: "failed",
      );
      await tester.pumpPanel([if (isDark) dark], at: unsavedWorkOf(work));

      final button = tester.widget<AppBarControl>(
        find.descendant(
          of: find.byType(StatusButton),
          matching: find.byType(AppBarControl),
        ),
      );
      expect(
        wcagContrast(button.color!, button.fill!),
        greaterThanOrEqualTo(4.5),
      );
    });
  }

  testWidgets("the unsaved work opens from the keyboard and Escape closes "
      "it", (tester) async {
    final work = testWorkSession();
    await work.submit<void>(
      "Host configuration",
      const SubmissionResult.rejected(message: failure),
      id: "failed",
    );
    final panel = await tester.pumpPanel(const [], at: unsavedWorkOf(work));

    await panel.press(LogicalKeyboardKey.tab);
    expect(panel.focused, "1 not saved");
    await panel.press(LogicalKeyboardKey.enter);
    expect(panel.unsaved.isOpen, isTrue);
    expect(panel.shows(failure), isTrue);

    await panel.press(LogicalKeyboardKey.escape);
    expect(panel.unsaved.isOpen, isFalse);
  });

  testWidgets("the sheet of a phone keeps a margin to the screen edge", (
    tester,
  ) async {
    final work = testWorkSession();
    await work.submit<void>(
      "Host configuration",
      const SubmissionResult.rejected(message: failure),
      id: "failed",
    );
    final panel = await tester.pumpPanel([
      window(phone),
    ], at: unsavedWorkOf(work));

    await panel.unsaved.open("1 not saved");

    final heading = tester.getRect(find.text("One change is not saved"));
    expect(heading.left, greaterThan(16));
    expect(heading.right, lessThanOrEqualTo(phone.width - 16));
    expect(panel.shows("Host configuration"), isTrue);
    await panel.unsaved.close();
    expect(panel.unsaved.isOpen, isFalse);
  });

  testWidgets("several drafts are saved at once, and the button leaves", (
    tester,
  ) async {
    final work = testWorkSession();
    textDraft(work, "lobby", label: "Name of the lobby", draft: "Hall");
    textDraft(work, "event", label: "Name of the event", draft: "Fair");
    final panel = await tester.pumpPanel(const [], at: unsavedWorkOf(work));
    await panel.unsaved.open("2 drafts");
    expect(panel.shows("You left 2 drafts open"), isTrue);

    await panel.tapOn(find.text("Save all 2"));

    expect(work.state.entries.values.any((entry) => entry.hasWork), isFalse);
    expect(panel.unsaved.isOpen, isFalse);
    expect(find.byType(StatusButton), findsNothing);
  });

  testWidgets("a failed save stays until it is dismissed", (tester) async {
    final work = testWorkSession();
    await work.submit<void>(
      "Host configuration",
      const SubmissionResult.rejected(message: failure),
      id: "failed",
    );
    final panel = await tester.pumpPanel(const [], at: unsavedWorkOf(work));

    await tester.pump(const Duration(seconds: 20));
    await panel.unsaved.open("1 not saved");
    expect(panel.shows(failure), isTrue);

    await panel.tapOn(panel.labeled("Dismiss").first);
    expect(panel.shows(failure), isFalse);
    expect(find.byType(StatusButton), findsNothing);
  });

  test("a draft tells about its own request, so that counts once", () {
    WorkEntryState draft(Object? submission) => WorkEntryState(
      id: WorkEntryId(
        driver: const WorkDriverId(domain: "value", scope: "host"),
        identity: 1,
      ),
      label: "Host",
      phase: "Save failed",
      hasWork: true,
      needsAttention: true,
      submission: submission,
    );
    LocalWorkState work(Object? submission) => LocalWorkState(
      entries: {draft(submission).id: draft(submission)},
      submissions: const [
        LocalWorkSubmissionState(
          id: 7,
          label: "Host",
          phase: LocalWorkSubmissionPhase.settled(
            LocalWorkKnownOutcome.rejected("Refused"),
            LocalWorkIntegration.applied(),
          ),
        ),
      ],
    );

    expect(work(7).submissionsNeedingCare, isEmpty);
    expect(work(null).submissionsNeedingCare, hasLength(1));
  });

  test("a draft on the page a person is on needs no reminder", () {
    WorkEntryState draft(LocalWorkDestinationState destination) =>
        WorkEntryState(
          id: WorkEntryId(
            driver: const WorkDriverId(domain: "value", scope: "host"),
            identity: destination,
          ),
          label: "Host",
          phase: "Changes await applying",
          hasWork: true,
          canSave: true,
          destination: destination,
        );

    expect(draft(LocalWorkDestinationState.current).needsCare, isFalse);
    expect(draft(LocalWorkDestinationState.available).needsCare, isTrue);
    expect(draft(LocalWorkDestinationState.unavailable).needsCare, isTrue);
  });

  testWidgets(
    "already confirmed submissions expire but uncertain outcomes do not",
    (tester) async {
      final journal = testWorkSession();

      final confirmed = MutationSubmission<void>(
        id: 1,
        label: "Saved",
        send: () async => const SubmissionResult.confirmed(null),
      );
      final uncertain = MutationSubmission<void>(
        id: 2,
        label: "Unknown",
        send: () async => throw StateError("Lost reply"),
      );
      await confirmed.run();
      await uncertain.run();
      journal
        ..track(confirmed)
        ..track(uncertain);

      await tester.pump(savedFeedbackDuration);
      expect(journal.submissions, [uncertain]);
      journal.dismiss(uncertain.id);
      expect(journal.submissions, [uncertain]);
    },
  );
}

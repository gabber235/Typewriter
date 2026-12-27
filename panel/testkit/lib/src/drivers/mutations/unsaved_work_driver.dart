import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/src/core/stage.dart";
import "package:typewriter_testkit/src/drivers/component_driver.dart";
import "package:typewriter_testkit/src/drivers/panel_driver.dart";

/// The work of a person that is not saved: the button in the app bar and the
/// card it opens.
final class UnsavedWorkDriver extends ComponentDriver {
  UnsavedWorkDriver(super.tester);

  /// Whether the card is open.
  bool get isOpen => find.byType(ReviewCard).evaluate().isNotEmpty;

  /// Opens the card through the button that reads [status], such as
  /// `1 not saved` or `1 draft`.
  Future<void> open(String status) => tapOn(labeled(status).first);

  /// Closes the card with Escape.
  Future<void> close() async {
    if (!isOpen) throw TestFailure("The unsaved work is not open");
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle();
  }

  /// The entry whose title reads [title].
  UnsavedEntryDriver entry(String title) => UnsavedEntryDriver(tester, title);
}

/// One draft or change in the open card.
final class UnsavedEntryDriver extends ComponentDriver {
  UnsavedEntryDriver(super.tester, this.title);

  final String title;

  Finder _within(String text) => find.descendant(
    of: find
        .ancestor(of: find.text(title), matching: find.byType(ReviewRow))
        .first,
    matching: find.text(text),
  );

  /// Whether the entry offers details.
  bool get hasDetails => _within("Details").evaluate().isNotEmpty || isExpanded;

  /// Whether the entry shows its details.
  bool get isExpanded => _within("Hide details").evaluate().isNotEmpty;

  /// Shows or hides the details.
  Future<void> toggleDetails() =>
      tapOn(_within(isExpanded ? "Hide details" : "Details"));

  /// Copies the entry's problem report, which stands below its details.
  Future<void> copyReport() async {
    if (!isExpanded) await toggleDetails();
    await tapOn(_within("Copy report"));
  }
}

/// The unsaved work of [session] in an app bar, for work that lives in a
/// session of its own rather than the panel's local work.
PanelLocation unsavedWorkOf(ScopedWorkSession session) =>
    PanelLocation.component(
      Scaffold(
        appBar: AppBar(
          actions: [
            StreamBuilder(
              initialData: session.state,
              stream: session.changes,
              builder: (context, snapshot) =>
                  UnsavedWorkStatus(state: snapshot.requireData, work: session),
            ),
          ],
        ),
      ),
    );

/// The unsaved work of the panel.
extension UnsavedWorkOnPanel on PanelDriver {
  /// The unsaved work in the app bar.
  UnsavedWorkDriver get unsaved => UnsavedWorkDriver(tester);

  /// How many changes wait to be saved, also those on the open page, of which
  /// the app bar says nothing.
  int get drafts => container
      .read(localWorkProvider)
      .entries
      .values
      .where((entry) => entry.hasWork)
      .length;
}

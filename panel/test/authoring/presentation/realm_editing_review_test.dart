import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  Future<(PanelDriver, AuthoredDraft)> openConflictingDraft(
    WidgetTester tester, {
    required Future<AuthoringDocument> Function(
      FakeRealm saved,
      AuthoredDraft fixture,
    )
    onRefresh,
  }) async {
    final fixture = AuthoredDraft.titled();
    final panel = await tester.pumpPanel(fixture.servedHeld);
    await panel.inspectDraft(fixture);
    final saved = panel.world.requireRealm;
    await panel.fieldAt(0).type("Mine");
    await tester.pump(const Duration(milliseconds: 250));
    await panel.settle();
    saved.answerRefresh = () => onRefresh(saved, fixture);
    saved.saves.single.reject(
      skir.CommitPreparedEditResponse.wrapConflictError(const []),
    );
    await panel.settle();
    await panel.tapOn(find.text("Review changes"));
    return (panel, fixture);
  }

  testWidgets("opening the review of a refused save compares it with the "
      "saved values the Realm reports as current", (tester) async {
    final (panel, _) = await openConflictingDraft(
      tester,
      onRefresh: (saved, fixture) {
        saved.remoteChange(
          (edit) => edit.set(
            authoredFieldLocation(fixture.resource, ["title"]),
            skir.DataValue.wrapStringValue("Theirs"),
          ),
        );
        return Future.value(saved.document);
      },
    );

    expect(panel.conflictReview.column("Yours"), ["Mine"]);
    expect(panel.conflictReview.column("Saved now"), ["Theirs"]);
    expect(panel.dialog.showing("Keep mine"), isTrue);
  });

  testWidgets("Use saved from the keyboard takes the saved value", (
    tester,
  ) async {
    final (panel, fixture) = await openConflictingDraft(
      tester,
      onRefresh: (saved, fixture) {
        saved.remoteChange(
          (edit) => edit.set(
            authoredFieldLocation(fixture.resource, ["title"]),
            skir.DataValue.wrapStringValue("Theirs"),
          ),
        );
        return Future.value(saved.document);
      },
    );

    Focus.of(tester.element(find.text("Use saved"))).requestFocus();
    await panel.settle();
    await panel.press(LogicalKeyboardKey.enter);

    expect(panel.shows("Use saved"), isFalse);
    expect(
      panel.working.resource(fixture.resource)?.authoredField("title"),
      skir.DataValue.wrapStringValue("Theirs"),
    );
  });

  testWidgets("for a resource removed elsewhere, Keep mine is disabled in "
      "the dialog", (tester) async {
    final (panel, _) = await openConflictingDraft(
      tester,
      onRefresh: (saved, fixture) {
        saved.remoteChange((edit) => edit.delete(fixture.resource));
        return Future.value(saved.document);
      },
    );

    expect(
      find.semantics.byLabel("Keep mine").evaluate().single.isEnabled,
      isFalse,
    );
    expect(panel.dialog.showing("Use saved"), isTrue);
  });

  testWidgets("unreadable saved values show their message", (tester) async {
    final (panel, _) = await openConflictingDraft(
      tester,
      onRefresh: (_, _) => Future.error(StateError("unreachable")),
    );

    expect(
      panel.shows(
        "The saved values could not be loaded. Your changes are still here.",
      ),
      isTrue,
    );
    expect(panel.shows("Keep mine"), isFalse);
  });
}

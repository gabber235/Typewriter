import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  testWidgets("an uncertain save never shows its request identity", (
    tester,
  ) async {
    const key = EditorResourceKey(scope: "test", identity: "uncertain");
    final snapshot = FakeEditorSnapshot(
      recordEditorDocument(
        {"name": skir.DataValue.wrapStringValue("canonical")},
        {"name": skir.TypeTemplate.wrapScalar(skir.ScalarKind.text)},
        1,
      ),
      validation: acceptTestEditorMutation,
    );
    final work = testWorkSession();
    final source = ValueEditingRegistration(
      targetId: key.identity,
      label: "Uncertain configuration",
      persistence: UncertainConfigurationResource(key, snapshot),
      snapshot: snapshot,
      commitPolicy: EditorCommitPolicy.applyResource,
    ).acquire(work);
    holdValueLease(work, key);
    source.update(
      editorRootPath.field("name"),
      skir.DataValue.wrapStringValue("local draft"),
    );
    await source.save();
    expect(source.phase, isA<EditGroupUncertain<ValueEditDocument>>());

    final panel = await tester.pumpPanel(const [], at: unsavedWorkOf(work));
    await panel.unsaved.open("1 not saved");

    expect(
      panel.shows("Nobody knows whether this was saved. Trying again is safe."),
      isTrue,
    );
    expect(
      panel.unsaved.entry("Uncertain configuration").hasDetails,
      isFalse,
      reason: "an uncertain outcome has no diagnostics to disclose",
    );
    expect(find.textContaining("not-a-uuid"), findsNothing);
    expect(find.bySemanticsLabel(RegExp("not-a-uuid")), findsNothing);
  });
}

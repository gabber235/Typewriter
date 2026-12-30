import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  final gate = ReusedBookFixture({"north": "9", "south": null});

  Future<PanelDriver> show(
    WidgetTester tester,
    skir.ResourceId resource, {
    skir.PresentationRole role = skir.PresentationRole.inspector,
    ValueChanged<skir.ResourceId>? openResource,
  }) async {
    final panel = await tester.pumpPanel(adaServing(gate.document));
    final workspace = await panel.openEditing();
    final inspection = AuthoredResourceInspection(
      resource: resource,
      workspace: workspace,
      commands: panel.world.requireRealm.commands,
      role: role,
      openResource: openResource,
    );
    await panel.showAbove(
      Scaffold(
        body: role == skir.PresentationRole.workspace
            ? inspection
            : SingleChildScrollView(child: inspection),
      ),
    );
    await panel.settle();
    return panel;
  }

  testWidgets("a book lists its uses, and what one fills in is changed there", (
    tester,
  ) async {
    final opened = <skir.ResourceId>[];
    final panel = await show(tester, gate.book, openResource: opened.add);

    expect(find.text("Uses (2)"), findsOneWidget);
    await panel.field("width of north").enter("12");
    await panel.eventually(
      () => expect(
        panel.working.filledBy(gate.use("north"), gate.width)?.authoredString,
        "12",
      ),
    );
    expect(panel.working.filledBy(gate.use("south"), gate.width), isNull);

    await panel.tapOn(find.text("south"));
    expect(opened, [gate.use("south")]);
  });

  testWidgets("a change to a used book names the uses that need a look and "
      "waits for Apply", (tester) async {
    final panel = await show(tester, gate.book);
    final workspace = await panel.openEditing();

    workspace
        .edit(
          label: "Require width",
          policy: EditorCommitPolicy.applyResource,
          apply: (edit) =>
              edit.set(gate.requiredAt, skir.DataValue.wrapBoolean(true)),
        )
        .requireAccepted();
    await panel.settle();

    expect(find.text("south has to fill in width"), findsOneWidget);
    expect(find.text("Apply"), findsOneWidget);
    expect(
      workspace.workspace.confirmed.usesToLookAt(panel.working),
      isNotEmpty,
      reason: "nothing is saved before Apply",
    );
  });

  testWidgets("a page viewed as a use shows what that use fills in", (
    tester,
  ) async {
    final panel = await show(
      tester,
      gate.page,
      role: skir.PresentationRole.workspace,
    );
    expect(find.text("3"), findsOneWidget);

    await panel.tapOn(find.text("The book itself"));
    await panel.tapOn(find.text("north").last);

    expect(find.text("9"), findsOneWidget);
    expect(find.text("3"), findsNothing);
  });

  testWidgets(
    "a page shows the inlets and outlets of its book that are on it",
    (tester) async {
      await show(tester, gate.page, role: skir.PresentationRole.workspace);

      expect(find.text("open it"), findsOneWidget);
      expect(find.text("opened"), findsOneWidget);
    },
  );

  testWidgets("a page shows a use from another page that it has a link to, and "
      "no other", (tester) async {
    await show(tester, gate.square, role: skir.PresentationRole.workspace);

    expect(find.text("Bell"), findsOneWidget);
    expect(find.text("north"), findsOneWidget);
    expect(find.text("south"), findsNothing);
  });
}

import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  testWidgets("what a value reads as shows every layer with its condition and "
      "its book, down to what is saved", (tester) async {
    final fixture = InspectorFixture();
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      fixture,
    ]);
    final realm = panel.world.requireRealm;
    final workspace = await panel.openEditing();
    skir.ValueLocation of(skir.ResourceId resource) =>
        skir.ValueLocation(resource: resource, path: fixture.path);
    realm.answerInspection = (request) async =>
        skir.InspectResourceResult.createResolved(
          revision: request.revision,
          sections: [
            skir.InspectorSection(
              id: skir.InspectorSectionId(
                part_: skir.PresentationPartId(
                  owner: testTypeId("Override"),
                  name: "layers",
                ),
                subjectType: typeUse("Speech"),
              ),
              writer: skir.InspectorWriter.readOnly,
              sources: [fixture.shared],
              local: null,
              fields: [
                skir.InspectorField(
                  path: editorRootPath.field("value"),
                  type: skir.TypeUse.wrapScalar(skir.ScalarKind.text),
                  expandable: false,
                  canPin: false,
                  layers: [
                    skir.InspectorLayer(
                      at: of(fixture.shared),
                      value: textValue("Halt"),
                      during: textValue("raid"),
                      book: fixture.subject,
                    ),
                    skir.InspectorLayer(
                      at: of(fixture.subject),
                      value: textValue("Welcome"),
                      during: null,
                      book: null,
                    ),
                  ],
                ),
              ],
            ),
          ],
        );
    final opened = <skir.ResourceId>[];
    await panel.showAbove(
      Scaffold(
        body: SingleChildScrollView(
          child: AuthoredResourceInspection(
            resource: fixture.subject,
            workspace: workspace,
            commands: realm.commands,
            commitPolicy: EditorCommitPolicy.applyResource,
            openResource: opened.add,
          ),
        ),
      ),
    );
    await panel.settle();

    expect(find.text("While raid"), findsOneWidget);
    expect(find.text("What is saved, or this default"), findsOneWidget);
    expect(
      tester.getTopLeft(find.text("Halt")).dy,
      lessThan(tester.getTopLeft(find.text("Welcome")).dy),
    );

    final document = workspace.document;
    await panel.tapOn(
      find.text(
        "${document.nameOf(fixture.shared)} in ${document.nameOf(fixture.subject)}",
      ),
    );
    expect(opened, [fixture.shared]);
  });
}

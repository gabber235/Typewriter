import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  final capability = skir.CapabilityId(value: "preview");

  skir.PresentationNode preview(skir.ExpressionNode payload) =>
      presentationNode(
        "preview",
        skir.PresentationElement.createComputedText(
          capability: capability,
          payload: payload,
        ),
      );

  final title = skir.ExpressionNode.createInput(
    binding: configuredValueBindingId,
    path: editorRootPath.field("title"),
  );

  skir.ComputationResult answer(List<Map<String, skir.DataValue>> runs) =>
      skir.ComputationResult.createSuccess(
        invocationId: skir.InvocationId(value: "one"),
        value: _record({
          "runs": skir.DataValue.createListValue(
            items: [
              for (final (index, run) in runs.indexed)
                skir.ListItem(
                  id: skir.ItemId(value: "$index"),
                  value: _record(run),
                ),
            ],
          ),
        }),
      );

  Map<String, skir.DataValue> run(
    String text, {
    int? color,
    bool bold = false,
  }) => {
    "text": skir.DataValue.wrapStringValue(text),
    if (color != null) "color": skir.DataValue.wrapInteger("$color"),
    "bold": skir.DataValue.wrapBoolean(bold),
  };

  TextSpan spanOf(WidgetTester tester, String text) {
    TextSpan? found;
    for (final rich in tester.widgetList<RichText>(find.byType(RichText))) {
      rich.text.visitChildren((span) {
        if (span is TextSpan && span.text == text) found = span;
        return found == null;
      });
    }
    return found!;
  }

  testWidgets("shows each run the Realm computes in its own style", (
    tester,
  ) async {
    final fixture = AuthoredDraft.titled(inspectorLayout: preview(title));
    final panel = await tester.pumpPanel([...fixture.servedHeld]);
    final asked = <skir.DataValue>[];
    panel.world.requireRealm.answerComputation = (id, payload) async {
      expect(id, capability);
      asked.add(payload);
      return answer([
        run("Welcome ", color: 0xFFFF5555),
        run("Ann", bold: true),
      ]);
    };

    await panel.editDraft(fixture);
    await panel.eventually(
      () => expect(find.textContaining("Welcome Ann"), findsOneWidget),
    );

    expect(asked, hasLength(1));
    expect(spanOf(tester, "Welcome ").style?.color, const Color(0xFFFF5555));
    expect(spanOf(tester, "Ann").style?.fontVariations, [boldWeight]);
  });

  testWidgets("says why when the Realm cannot compute the text", (
    tester,
  ) async {
    final fixture = AuthoredDraft.titled(inspectorLayout: preview(title));
    final panel = await tester.pumpPanel([...fixture.servedHeld]);
    panel.world.requireRealm.answerComputation = (_, _) async =>
        skir.ComputationResult.createPermissionDeniedError(
          invocationId: skir.InvocationId(value: "one"),
          message: "You may not preview this",
        );

    await panel.editDraft(fixture);

    await panel.eventually(
      () => expect(find.text("You may not preview this"), findsOneWidget),
    );
  });
}

skir.DataValue _record(Map<String, skir.DataValue> fields) =>
    skir.DataValue.createRecord(
      fields: [
        for (final MapEntry(:key, :value) in fields.entries)
          skir.FieldValue(name: key, value: value),
      ],
    );

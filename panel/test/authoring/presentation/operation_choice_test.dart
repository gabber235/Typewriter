import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  testWidgets("an operation choice shows its whole title, is named by it and "
      "submits the chosen answer", (tester) async {
    const title =
        "Choose which of the existing page memberships this entry should "
        "leave before it moves to the destination page you picked";
    final fixture = AuthoredGraphFixture();
    final choiceId = skir.PreparationChoiceId(value: "membership");
    final occurrence = fixture.memberships[fixture.source]!;
    final answers = <List<skir.PreparationChoiceAnswer>>[];
    final panel = await fixture.showSourceItem(tester);
    fixture.realmDouble.answerPrepareAction = (request) async {
      final operation =
          (request.action as skir.AuthoringAction_operationWrapper).value;
      answers.add(operation.choices.toList());
      if (answers.length > 1) {
        return skir.AuthoringActionResult.createPermissionDeniedError(
          diagnostics: const [],
        );
      }
      return skir.AuthoringActionResult.createNeedsInput(
        invocationId: request.invocation.invocationId,
        inputRevision: request.inputRevision,
        normalizedInput: operation.input,
        problems: const [],
        choices: [
          skir.PreparationChoice.createSource(
            choiceId: choiceId,
            label: title,
            candidates: [
              skir.PreparationSourceOption(
                label: "First page",
                occurrence: occurrence,
              ),
            ],
          ),
        ],
      );
    };
    await panel.resources.row("Source").operations.choose("Move to");

    final paragraph = tester.paragraphOf(title);
    expect(paragraph.didExceedMaxLines, isFalse);
    expect(
      paragraph.size.height,
      greaterThan(
        paragraph.getFullHeightForCaret(const TextPosition(offset: 0)) * 1.5,
      ),
    );
    final context = tester.element(find.text(title));
    expect(Surface.colorOf(context), context.colors.surfaceRaised);

    final dropdown = find.bySemanticsLabel(RegExp("^$title"));
    expect(dropdown, findsOneWidget);
    expect(
      tester.getRect(dropdown).top - tester.getRect(find.text(title)).bottom,
      6,
    );
    await panel.tapOn(dropdown);
    await panel.tapOn(find.text("First page").last);
    expect(tester.getSemantics(dropdown).label, startsWith(title));
    expect(tester.getSemantics(dropdown).value, "First page");

    await panel.tapOn(find.text("Submit"));
    expect(answers, [
      isEmpty,
      [
        skir.PreparationChoiceAnswer.createSource(
          choiceId: choiceId,
          occurrence: occurrence,
        ),
      ],
    ]);
    await panel.tapOn(find.text("Close"));
  });
}

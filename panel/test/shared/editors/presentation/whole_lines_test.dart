import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  Future<RenderParagraph> pump(WidgetTester tester, double height) async {
    await tester.showComponent(
      Center(
        child: SizedBox(
          width: 120,
          height: height,
          child: PortablePresentationNodeRenderer(
            node: presentationNode(
              "text",
              textElement(
                skir.ExpressionNode.wrapLiteral(
                  skir.DataValue.wrapStringValue(
                    "The lighthouse keeper who forgot the sea and the shore",
                  ),
                ),
                sizing: skir.TextSizing.wrapExact(
                  skir.ExpressionNode.wrapLiteral(skir.DataValue.wrapFloat(16)),
                ),
                paragraph: skir.TextParagraph(
                  maxLines: 4,
                  overflow: skir.PresentationTextOverflow.ellipsis,
                  softWrap: true,
                  selectable: false,
                  tone: skir.PresentationTextTone.primary,
                ),
              ),
            ),
            scope: PortablePresentationScope(
              operations: testPortableOperations(),
              bindings: const {},
              budget: skir.EvaluationBudget(
                maxSteps: 100,
                maxCollectionItems: 100,
              ),
            ),
          ),
        ),
      ),
    );
    return tester.renderObject(find.byType(RichText).last);
  }

  testWidgets("a text never ends in the middle of a line", (tester) async {
    final all = (await pump(tester, 400)).textSize.height;
    final line = all / 4;

    final short = await pump(tester, line * 2.6);
    expect(short.textSize.height, closeTo(line * 2, 1));

    final again = await pump(tester, 400);
    expect(again.textSize.height, all);
  });

  testWidgets("a text that has no room for one whole line is left out", (
    tester,
  ) async {
    final line = (await pump(tester, 400)).textSize.height / 4;
    final text = find.byType(PortablePresentationNodeRenderer).first;
    expect(text, paints..paragraph());

    await pump(tester, line * 0.8);
    expect(text, isNot(paints..paragraph()));
  });
}

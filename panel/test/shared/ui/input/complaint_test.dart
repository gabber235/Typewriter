import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  const problem = "Enter whole seconds";

  Widget parsed() => ValidatedTextField<int>(
    semanticLabel: "Delay",
    value: 30,
    format: FieldFormat.by(
      read: (text) =>
          int.tryParse(text) ?? (throw const FormatException(problem)),
    ),
    onChanged: (_) {},
  );
  Widget checked() => EditorTextField(
    semanticLabel: "Delay",
    text: "30",
    validator: (text) => int.tryParse(text ?? "") == null ? problem : null,
  );

  for (final (kind, field) in [
    ("a field that reads a value", parsed),
    ("a field with a check", checked),
  ]) {
    testWidgets("$kind waits with a problem until the typing stops", (
      tester,
    ) async {
      final panel = await tester.showComponent(field());
      final input = find.bySemanticsLabel("Delay");

      await tester.enterText(input, "s");
      await tester.pump(const Duration(milliseconds: 600));
      await tester.enterText(input, "so");
      await tester.pump(const Duration(milliseconds: 600));
      expect(panel.shows(problem), isFalse, reason: "still typing");

      await tester.pump(const Duration(milliseconds: 600));
      await tester.pumpAndSettle();
      expect(panel.shows(problem), isTrue);
    });

    testWidgets("$kind keeps a told problem until it is solved", (
      tester,
    ) async {
      final panel = await tester.showComponent(field());
      final input = find.bySemanticsLabel("Delay");
      await tester.enterText(input, "soon");
      FocusManager.instance.primaryFocus!.unfocus();
      await tester.pumpAndSettle();
      expect(panel.shows(problem), isTrue, reason: "left the field");

      await tester.tap(input);
      await tester.pumpAndSettle();
      expect(panel.shows(problem), isTrue, reason: "came back");
      await tester.enterText(input, "soo");
      await tester.pumpAndSettle();
      expect(panel.shows(problem), isTrue, reason: "typed on");
      await tester.enterText(input, "45");
      await tester.pumpAndSettle();
      expect(panel.shows(problem), isFalse, reason: "solved");
    });
  }
}

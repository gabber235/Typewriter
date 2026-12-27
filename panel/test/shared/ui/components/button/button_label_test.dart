import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  for (final (from, to) in [
    ("New book", "Creating"),
    ("Publish", "Publishing"),
    ("Delete this book", "Deleting"),
  ]) {
    testWidgets("a button goes straight to its new width from $from to $to", (
      tester,
    ) async {
      final text = ValueNotifier(from);
      addTearDown(text.dispose);
      await tester.showComponent(
        Center(
          child: ValueListenableBuilder(
            valueListenable: text,
            builder: (_, text, _) => Button(label: text, onPressed: () {}),
          ),
        ),
      );
      double width() => tester.getSize(find.byType(ButtonLabel)).width;
      final widths = [width()];

      text.value = to;
      for (var frame = 0; frame < 60; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        widths.add(width());
      }

      expect(find.text(to), findsOneWidget);
      final grows = widths.last >= widths.first;
      for (final (index, now) in widths.indexed.skip(1)) {
        expect(
          now,
          grows
              ? greaterThanOrEqualTo(widths[index - 1] - 0.01)
              : lessThanOrEqualTo(widths[index - 1] + 0.01),
          reason: "frame $index of $widths",
        );
      }
    });
  }
}

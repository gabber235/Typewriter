import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  testWidgets(
    "every admonition kind stays readable in both themes on plain and colored surfaces",
    (tester) async {
      final brightness = ValueNotifier(Brightness.light);
      addTearDown(brightness.dispose);

      Widget stack(String prefix) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Admonition.info(child: Text("$prefix info")),
          Admonition.warning(child: Text("$prefix warning")),
          Admonition.success(child: Text("$prefix success")),
          Admonition.danger(child: Text("$prefix danger")),
        ],
      );

      await tester.pumpPanel(
        const [],
        at: PanelLocation.component(
          ValueListenableBuilder(
            valueListenable: brightness,
            builder: (_, value, _) => Theme(
              data: buildTheme(value),
              child: Surface(
                color: buildTheme(value).colors.canvas,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      stack("plain"),
                      Surface(color: Colors.amber, child: stack("colored")),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      for (final value in Brightness.values) {
        brightness.value = value;
        await tester.pumpAndSettle();
        for (final surface in const ["plain", "colored"]) {
          for (final kind in const ["info", "warning", "success", "danger"]) {
            final label = "$surface $kind";
            final context = tester.element(find.text(label));
            final ink = tester.paragraphOf(label).text.style!.color!;
            final background = Surface.colorOf(context);
            expect(
              IconTheme.of(context).color,
              ink,
              reason: "$label in $value",
            );
            expect(
              wcagContrast(ink, background),
              greaterThanOrEqualTo(4.5),
              reason: "$label in ${value.name}",
            );
          }
        }
      }
    },
  );
}

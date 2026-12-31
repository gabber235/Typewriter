import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  testWidgets("covers what lies under its words, and nothing around it", (
    tester,
  ) async {
    final film = await tester.filmArrival(
      SizedBox(
        width: 400,
        height: 300,
        child: ColoredBox(
          color: Colors.white,
          child: Center(
            child: XRayNote(
              state: XRayState(
                entry: skir.ResourceId(value: "bell"),
                holds: true,
                told: "Rings",
              ),
              visits: const [],
              nameOf: (_) => null,
              pageOf: (_) => null,
              onGo: (_) {},
              onClear: (_) {},
              onReplay: (_) {},
            ),
          ),
        ),
      ),
    );
    final last = film.length - 1;
    final words = tester.getRect(find.text("Rings"));
    expect(
      film.lightAt(last, words.centerRight + const Offset(1, 0)),
      lessThan(60),
    );
    expect(
      film.lightAt(last, words.centerRight + const Offset(24, 0)),
      greaterThan(245),
    );
  });
}

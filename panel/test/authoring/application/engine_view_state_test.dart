import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

void main() {
  test(
    "the view decides whether to reconnect independently of reason text",
    () {
      const pane = EngineViewState(view: "pane", status: EngineViewStatus.open);
      final reason = skir.EventReason(
        code: "changed",
        message: "Access changed",
      );
      EngineViewStatus end(skir.ViewChanged_Change change) => pane
          .apply(
            skir.ViewChanged(
              tab: skir.SessionId(value: "tab"),
              view: "pane",
              sequence: 1,
              change: change,
            ),
          )
          .status;

      expect(
        end(skir.ViewChanged_Change.wrapDenied(reason)),
        EngineViewStatus.denied,
      );
      expect(
        end(skir.ViewChanged_Change.wrapEnded(reason)),
        EngineViewStatus.lost,
      );
    },
  );

  test("a pane forgets the newest evidence on refusal or a missed change", () {
    skir.ViewChanged hint(int change, String watch, int? newest) =>
        skir.ViewChanged(
          tab: skir.SessionId(value: "tab"),
          view: "pane",
          sequence: change,
          change: skir.ViewChanged_Change.createEvidence(
            watch: watch,
            sequence: newest,
          ),
        );

    const pane = EngineViewState(view: "pane", status: EngineViewStatus.open);
    final both = pane.apply(hint(1, "player", 8)).apply(hint(2, "server", 2));
    expect(both.evidence, {"player": 8, "server": 2});
    final refused = both.apply(hint(3, "player", null));
    expect(refused.evidence, {"server": 2});
    final lost = refused.apply(hint(5, "server", 9));
    expect(lost.status, EngineViewStatus.lost);
    expect(lost.evidence, isEmpty);
  });
}

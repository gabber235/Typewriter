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
}

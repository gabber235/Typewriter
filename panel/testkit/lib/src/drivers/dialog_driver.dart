import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/src/drivers/component_driver.dart";
import "package:typewriter_testkit/src/drivers/semantics.dart";
import "package:typewriter_testkit/src/drivers/shared/holding.dart";

/// The dialog in front of the panel, found by the message it shows.
final class DialogDriver extends ComponentDriver {
  DialogDriver(super.tester);

  /// Whether a dialog shows [message].
  bool showing(String message) => _dialog(message) != null;

  /// Whether the dialog showing [message] tells [words] as well.
  bool tells(String words, {required String message}) {
    var told = false;
    bool look(SemanticsNode node) {
      told = told || node.spoken.contains(words);
      node.visitChildren(look);
      return !told;
    }

    look(
      _dialog(message) ?? (throw TestFailure("No dialog shows \"$message\"")),
    );
    return told;
  }

  SemanticsNode? _dialog(String message) {
    final nodes = find.semantics
        .byPredicate((node) => node.spoken.contains(message))
        .evaluate();
    return nodes.isEmpty ? null : nodes.last.route;
  }

  /// Holds the button [label] of the dialog showing [message] until it says yes.
  Future<void> hold(String label, {required String message}) async {
    final dialog =
        _dialog(message) ?? (throw TestFailure("No dialog shows \"$message\""));
    await tester.holdAt(dialog.button(label).screenRect.center);
  }

  /// Chooses the button [label] of the dialog showing [message].
  Future<void> choose(String label, {required String message}) async {
    final dialog =
        _dialog(message) ?? (throw TestFailure("No dialog shows \"$message\""));
    await tester.tapAt(dialog.button(label).screenRect.center);
    await settle();
  }
}

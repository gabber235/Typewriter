import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

final _code = joinCode("code", createdAt: DateTime.utc(2024));

void main() {
  for (final (selected, key, primary, invoked) in [
    (false, LogicalKeyboardKey.space, false, ["toggle"]),
    (false, LogicalKeyboardKey.keyA, true, ["select all"]),
    (false, LogicalKeyboardKey.keyC, true, ["copy"]),
    (true, LogicalKeyboardKey.escape, false, ["clear"]),
    (true, LogicalKeyboardKey.keyC, true, <String>[]),
    (false, LogicalKeyboardKey.delete, false, ["revoke"]),
    (true, LogicalKeyboardKey.delete, false, ["revoke selection"]),
  ]) {
    testWidgets("${keyName(key, primary: primary)} on "
        "${selected ? "a selected" : "an unselected"} join code row invokes "
        "${invoked.isEmpty ? "nothing" : invoked.single}", (tester) async {
      final row = await tester.pumpJoinCodeRow(_code, selected: selected);

      await row.press(key, primary: primary);

      expect(row.invoked, invoked);
    });
  }
}

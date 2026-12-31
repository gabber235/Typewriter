import "package:flutter_test/flutter_test.dart";
import "package:typewriter_testkit/architecture.dart";

/// A command list with one good command and one of every kind of mistake.
const _list = """
const commandGroups = [
  CommandGroup(
    title: "Listed",
    sections: [
      CommandSection([ListedCommands.used, ListedCommands.unused]),
      CommandSection(
        [
          ListedCommands.left,
          ListedCommands.scroll,
          ListedCommands.answered,
          ListedCommands.ignored,
        ],
        title: "More",
      ),
    ],
  ),
];

abstract final class ListedCommands {
  static const used = ItemCommand(id: "used");
  static const unused = ItemCommand(id: "unused");
  static const forgotten = GlobalCommand(id: "forgotten");
  static const left = DirectionCommand(id: "left");
  static const scroll = GlobalCommand(
    id: "scroll",
    intent: CommandFlutterIntent(ScrollIntent()),
  );
  static const answered = GlobalCommand(
    id: "answered",
    intent: CommandFlutterIntent(AnsweredIntent()),
  );
  static const ignored = GlobalCommand(
    id: "ignored",
    intent: CommandFlutterIntent(IgnoredIntent()),
  );
}

abstract final class UnlistedCommands {
  static const hidden = ModeCommand(id: "hidden");
}
""";

const _widget = """
final shortcuts = [
  ActionShortcut(command: ListedCommands.used),
  if (ListedCommands.forgotten.isHeld) UnlistedCommands.hidden,
];
class AnsweredIntent extends Intent {}
class IgnoredIntent extends Intent {}
final actions = CallbackAction<AnsweredIntent>();
final loose = const SingleActivator(LogicalKeyboardKey.keyQ);
""";

void main() {
  group("the panel", () {
    late final scan = CommandScan.panel();

    test("declares commands the scan can find", () {
      expect(scan.declared, contains("ItemCommands.delete"));
    });

    test("shows every command in the overview", () {
      expect(
        scan.ungrouped,
        isEmpty,
        reason: "Add these commands to commandGroups.",
      );
    });

    test("uses every command", () {
      expect(
        scan.unused,
        isEmpty,
        reason: "Nothing ever uses these commands. Delete them?",
      );
    });

    test("handles keys only through commands", () {
      expect(
        scan.looseKeys,
        isEmpty,
        reason: "The overview cannot show these keys. Use a command.",
      );
    });
  });

  group("the scan", () {
    final scan = CommandScan({
      commandListLibrary: _list,
      "features/loose.dart": _widget,
      "shared/shortcuts/key_chord.dart":
          "final fine = LogicalKeyboardKey.keyQ;",
    });

    test("finds commands the overview misses", () {
      expect(scan.ungrouped, {
        "ListedCommands.forgotten",
        "UnlistedCommands.hidden",
      });
    });

    test("finds commands nothing offers and whose intent nothing answers", () {
      expect(scan.unused, {"ListedCommands.unused", "ListedCommands.ignored"});
    });

    test("finds keys outside the command system", () {
      expect(scan.looseKeys, [
        "features/loose.dart:8 uses SingleActivator instead of a command",
        "features/loose.dart:8 uses LogicalKeyboardKey instead of a command",
      ]);
    });
  });
}

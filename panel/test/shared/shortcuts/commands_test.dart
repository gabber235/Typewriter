import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  test("every command has its own ID, a label and a description", () {
    final ids = <String>{};
    for (final command in allCommands) {
      expect(ids.add(command.id), isTrue, reason: "${command.id} exists twice");
      expect(command.label, isNotEmpty, reason: command.id);
      expect(command.description, endsWith("."), reason: command.id);
    }
  });

  test("a command that sends an intent names its exact type", () {
    for (final command in allCommands) {
      if (command.intent case final sent?) {
        expect(sent.type, sent.intent.runtimeType, reason: command.id);
      }
    }
  });

  test("no two commands that work at the same moment start with one key", () {
    const bindings = KeyBindings();
    // Two keys that can both not be changed are shared on purpose, such as
    // Page Up for scrolling and for a big step in a slider.
    final clashes = [
      for (final command in allCommands)
        for (final chord in bindings.editableChordsOf(command))
          for (final other in allCommands)
            if (command.worksAlongside(other) &&
                [
                  ...bindings.editableChordsOf(other),
                  ...bindings.fixedChordsOf(other),
                ].any(chord.overlaps))
              "${command.id} and ${other.id} share $chord",
    ];
    expect(clashes, isEmpty);
  });

  test("a chord that may be held with Shift clashes with the shifted one", () {
    const loose = KeyChord(LogicalKeyboardKey.keyD, optionalShift: true);
    const shifted = KeyChord(LogicalKeyboardKey.keyD, shift: true);
    const other = KeyChord(LogicalKeyboardKey.keyD, alt: true);

    expect(loose.overlaps(shifted), isTrue);
    expect(shifted.overlaps(loose), isTrue);
    expect(loose.overlaps(other), isFalse);
  });

  test("the color format has one digit for every format", () {
    expect(
      const KeyBindings().chordsOf(FieldCommands.chooseColorFormat),
      hasLength(ColorFieldFormat.values.length),
    );
  });

  test("commands of different modes may share a key", () {
    const chord = [KeyChord(LogicalKeyboardKey.keyS)];
    ModeCommand inMode(String id, CommandMode mode) => ModeCommand(
      mode: mode,
      id: id,
      label: id,
      description: "Test.",
      keys: const EditableKeys(chord),
    );
    final move = inMode("a", CommandMode.move);
    final resize = inMode("b", CommandMode.resize);
    final alsoResize = inMode("c", CommandMode.resize);

    expect(move.worksAlongside(resize), isFalse);
    expect(resize.worksAlongside(alsoResize), isTrue);
  });

  test("Enter and the digits also answer on the number pad", () {
    const enter = KeyChord(LogicalKeyboardKey.enter);
    const one = KeyChord(LogicalKeyboardKey.digit1);
    Iterable<LogicalKeyboardKey> triggers(KeyChord chord) =>
        chord.activators().map((activator) => activator.trigger);

    expect(triggers(enter), contains(LogicalKeyboardKey.numpadEnter));
    expect(triggers(one), contains(LogicalKeyboardKey.numpad1));
  });

  test("a slash with Shift is a question mark, a slash alone is not", () {
    const question = KeyChord(LogicalKeyboardKey.question, optionalShift: true);

    expect(
      [
        for (final activator in question.activators())
          if (activator.trigger == LogicalKeyboardKey.slash) activator.shift,
      ],
      [true],
    );
  });

  testWidgets("Page Down shows what is below and Page Up goes back", (
    tester,
  ) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    final panel = await tester.pumpPanel(
      const [],
      at: PanelLocation.component(
        SizedBox(
          height: 200,
          child: SingleChildScrollView(
            controller: scroll,
            child: const Column(
              children: [
                Focus(autofocus: true, child: SizedBox(height: 40)),
                SizedBox(height: 2000),
              ],
            ),
          ),
        ),
      ),
    );

    await panel.press(LogicalKeyboardKey.pageDown);
    expect(scroll.offset, greaterThan(0));
    await panel.press(LogicalKeyboardKey.pageUp);
    expect(scroll.offset, 0);
  });
}

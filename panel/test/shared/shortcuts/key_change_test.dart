import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  final defaults = KeyBindings();
  const v = KeyChord(LogicalKeyboardKey.keyV);
  const d = KeyChord(LogicalKeyboardKey.keyD);

  PossibleKeyChange possible(KeyChange change) => switch (change) {
    final PossibleKeyChange change => change,
    RefusedKeyChange(:final reason) => fail("Refused: $reason"),
  };
  String refused(KeyChange change) => switch (change) {
    RefusedKeyChange(:final reason) => reason,
    PossibleKeyChange() => fail("Was possible"),
  };
  Iterable<LogicalKeyboardKey> keysOf(KeyBindings bindings, Command command) =>
      bindings.chordsOf(command).map((chord) => chord.key);

  test("the direction keys of a command are found once for all who ask", () {
    final asked = defaults.boundChordsOf(NavigationCommands.moveFocus);

    expect(asked, isNotEmpty);
    expect(defaults.boundChordsOf(NavigationCommands.moveFocus), same(asked));
  });

  test("a free key takes the place of the old one", () {
    final change = possible(
      defaults.change(
        ItemCommands.create,
        v,
        replaced: const KeyChord(LogicalKeyboardKey.keyN),
      ),
    );

    expect(change.losing, isEmpty);
    expect(change.bindings.chordsOf(ItemCommands.create), [v]);
  });

  test("a taken key names who loses it, and they keep their other keys", () {
    final change = possible(defaults.change(ItemCommands.create, d));

    expect(change.losing, [ItemCommands.delete]);
    expect(keysOf(change.bindings, ItemCommands.create), [
      LogicalKeyboardKey.keyN,
      LogicalKeyboardKey.keyD,
    ]);
    expect(keysOf(change.bindings, ItemCommands.delete), [
      LogicalKeyboardKey.delete,
      LogicalKeyboardKey.backspace,
      LogicalKeyboardKey.keyX,
    ]);
  });

  test("a new key for an edge still takes bigger steps with Shift", () {
    final change = possible(defaults.change(SidePanelCommands.moveEdgeLeft, v));

    expect(
      change.bindings
          .chordsOf(SidePanelCommands.moveEdgeLeft)
          .last
          .optionalShift,
      isTrue,
    );
  });

  test("the commands that ask for a direction follow its new key", () {
    final change = possible(
      defaults.change(
        NavigationCommands.goLeft,
        v,
        replaced: const KeyChord(LogicalKeyboardKey.keyH),
      ),
    );

    expect(change.losing, isEmpty);
    expect(keysOf(change.bindings, BoardCommands.moveItems), [
      LogicalKeyboardKey.keyV,
      LogicalKeyboardKey.arrowLeft,
      LogicalKeyboardKey.keyJ,
      LogicalKeyboardKey.arrowDown,
      LogicalKeyboardKey.keyK,
      LogicalKeyboardKey.arrowUp,
      LogicalKeyboardKey.keyL,
      LogicalKeyboardKey.arrowRight,
    ]);
  });

  test("taking a direction letter names the direction, not its followers", () {
    final change = possible(
      defaults.change(
        ItemCommands.create,
        const KeyChord(LogicalKeyboardKey.keyH),
      ),
    );

    expect(change.losing, [NavigationCommands.goLeft]);
  });

  test("a key of a place inside another place is taken", () {
    final change = possible(
      defaults.change(
        SidePanelCommands.moveEdgeLeft,
        const KeyChord(LogicalKeyboardKey.keyF),
      ),
    );

    expect(change.losing, contains(FieldCommands.favoriteColor));
  });

  test("a default key comes back once the command that took it is reset", () {
    final taken = possible(defaults.change(ItemCommands.create, d)).bindings;
    expect(taken.isCustom(ItemCommands.delete), isFalse);

    final back = taken.reset(ItemCommands.create);

    expect(back.custom, isEmpty);
    expect(
      back.chordsOf(ItemCommands.delete),
      defaults.chordsOf(ItemCommands.delete),
    );
  });

  test("a key the user chose can be taken over by another command", () {
    final first = possible(defaults.change(ItemCommands.create, v)).bindings;

    final second = possible(first.change(ItemCommands.delete, v));

    expect(second.losing, [ItemCommands.create]);
    expect(keysOf(second.bindings, ItemCommands.create), [
      LogicalKeyboardKey.keyN,
    ]);
    expect(
      keysOf(second.bindings, ItemCommands.delete),
      contains(LogicalKeyboardKey.keyV),
    );
  });

  test("a default key added back by hand is the default again", () {
    final without = defaults.without(
      ItemCommands.delete,
      defaults.chordsOf(ItemCommands.delete)[2],
    );
    expect(without.isCustom(ItemCommands.delete), isTrue);

    final back = possible(without.change(ItemCommands.delete, d));

    expect(back.bindings.custom, isEmpty);
  });

  test("a direction key leaves combinations the browser keeps alone", () {
    final change = possible(
      defaults.change(
        NavigationCommands.goUp,
        const KeyChord(LogicalKeyboardKey.keyW),
        replaced: const KeyChord(LogicalKeyboardKey.keyK),
      ),
    );

    expect(
      keysOf(change.bindings, BoardCommands.moveItems),
      contains(LogicalKeyboardKey.keyW),
    );
    expect(
      keysOf(change.bindings, NavigationCommands.switchPane),
      isNot(contains(LogicalKeyboardKey.keyW)),
    );
  });

  test("a key that writes nothing works while typing", () {
    const f2 = KeyChord(LogicalKeyboardKey.f2);

    final change = possible(defaults.change(GeneralCommands.search, f2));

    expect(change.bindings.chordsOf(GeneralCommands.search), contains(f2));
  });

  testWidgets("a pressed key keeps Shift unless Shift makes the character", (
    tester,
  ) async {
    KeyChord? pressed;
    bool listen(KeyEvent event) {
      if (event is KeyDownEvent) pressed = KeyChord.pressed(event) ?? pressed;
      return false;
    }

    HardwareKeyboard.instance.addHandler(listen);
    addTearDown(() => HardwareKeyboard.instance.removeHandler(listen));
    await tester.sendKeyDownEvent(
      LogicalKeyboardKey.shiftLeft,
      platform: "web",
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.f10, platform: "web");
    expect(pressed, const KeyChord(LogicalKeyboardKey.f10, shift: true));

    await tester.sendKeyEvent(
      LogicalKeyboardKey.question,
      platform: "web",
      physicalKey: PhysicalKeyboardKey.slash,
    );
    expect(
      pressed,
      const KeyChord(LogicalKeyboardKey.question, optionalShift: true),
    );
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft, platform: "web");
  });

  testWidgets("a digit goes by where its key is on the keyboard", (
    tester,
  ) async {
    const one = KeyChord(LogicalKeyboardKey.digit1);
    const withShift = KeyChord(LogicalKeyboardKey.digit1, shift: true);
    final pressed = <KeyChord?>[];
    final answers = <(bool, bool)>[];
    bool listen(KeyEvent event) {
      if (event is! KeyDownEvent) return false;
      if (event.physicalKey != PhysicalKeyboardKey.digit1) return false;
      pressed.add(KeyChord.pressed(event));
      answers.add((one.accepts(event), withShift.accepts(event)));
      return false;
    }

    HardwareKeyboard.instance.addHandler(listen);
    addTearDown(() => HardwareKeyboard.instance.removeHandler(listen));
    Future<void> press(LogicalKeyboardKey writes) => tester.sendKeyEvent(
      writes,
      platform: "web",
      physicalKey: PhysicalKeyboardKey.digit1,
    );

    // French: the key writes & and takes Shift for the digit.
    await press(LogicalKeyboardKey.ampersand);
    await tester.sendKeyDownEvent(
      LogicalKeyboardKey.shiftLeft,
      platform: "web",
    );
    await press(LogicalKeyboardKey.digit1);
    // English: the key takes Shift for the exclamation mark.
    await press(LogicalKeyboardKey.exclamation);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft, platform: "web");

    expect(pressed, [one, withShift, withShift]);
    expect(answers, [(true, false), (false, true), (false, true)]);
  });

  test("a removed key leaves the command without a key", () {
    final bindings = defaults.without(
      ItemCommands.create,
      const KeyChord(LogicalKeyboardKey.keyN),
    );

    expect(bindings.chordsOf(ItemCommands.create), isEmpty);
    expect(bindings.isCustom(ItemCommands.create), isTrue);
  });

  test("a plain letter, also with Shift, can start a command", () {
    for (final chord in [
      v,
      const KeyChord(LogicalKeyboardKey.keyJ, shift: true),
    ]) {
      expect(
        defaults.change(GeneralCommands.search, chord),
        isA<PossibleKeyChange>(),
      );
    }
  });

  test("keys that would break something are refused with the reason", () {
    KeyChord key(LogicalKeyboardKey key) => KeyChord(key);

    expect(
      refused(
        defaults.change(ItemCommands.create, key(LogicalKeyboardKey.enter)),
      ),
      contains(ItemCommands.activate.label),
    );
    expect(
      refused(
        defaults.change(ItemCommands.create, key(LogicalKeyboardKey.arrowUp)),
      ),
      contains("needs this shortcut"),
    );
    expect(
      refused(defaults.change(SearchCommands.showNewOrder, v)),
      contains("typing"),
    );
    expect(
      refused(
        defaults.change(
          ItemCommands.create,
          const KeyChord(LogicalKeyboardKey.keyW, primary: true),
        ),
      ),
      contains("browser"),
    );
    expect(
      refused(
        defaults.change(
          GeneralCommands.search,
          const KeyChord(LogicalKeyboardKey.keyV, primary: true),
        ),
      ),
      contains("editing text"),
    );
    expect(
      refused(
        defaults.change(
          NavigationCommands.goLeft,
          const KeyChord(LogicalKeyboardKey.keyV, shift: true),
        ),
      ),
      contains("Press a single key"),
    );
    expect(
      refused(
        defaults.change(
          SearchCommands.showNewOrder,
          key(LogicalKeyboardKey.numpadMultiply),
        ),
      ),
      contains("typing"),
    );
    expect(
      refused(
        defaults.change(
          SidePanelCommands.moveEdgeLeft,
          const KeyChord(LogicalKeyboardKey.exclamation, optionalShift: true),
        ),
      ),
      contains("Shift already changes"),
    );
    expect(
      refused(
        defaults.change(ItemCommands.create, key(LogicalKeyboardKey.keyN)),
      ),
      contains("already use"),
    );
  });

  group("the keys kept on this device", () {
    ProviderContainer device(FakeLocalStorage storage) =>
        ProviderContainer.test(
          overrides: [deviceStorageProvider.overrideWithValue(storage)],
        );

    test("are there again in the next session", () {
      final storage = FakeLocalStorage();
      final change = possible(defaults.change(ItemCommands.create, d));
      device(storage).read(customKeysProvider.notifier).use(change.bindings);

      final next = device(storage).read(keyBindingsProvider);

      for (final command in allCommands) {
        expect(
          next.chordsOf(command),
          change.bindings.chordsOf(command),
          reason: command.id,
        );
      }
    });

    test("survive an entry that makes no sense", () {
      final storage = FakeLocalStorage({
        CustomKeys.storageKey: jsonEncode({
          "gone": [v],
          "delete": "nonsense",
          "create": [v],
        }),
      });

      expect(device(storage).read(customKeysProvider), {
        "create": [v],
      });
    });

    test("are the defaults when the storage cannot be read", () {
      final storage = FakeLocalStorage({CustomKeys.storageKey: "{"});

      expect(device(storage).read(customKeysProvider), isEmpty);
    });
  });
}

import "package:typewriter_panel/typewriter_panel.dart";

part "key_change.freezed.dart";

/// What happens when the user gives a command another key.
@freezed
sealed class KeyChange with _$KeyChange {
  /// The keys can change to [bindings]. The commands in [losing] then lose a
  /// key they have now, so ask first when there are any.
  const factory KeyChange.possible(KeyBindings bindings, List<Command> losing) =
      PossibleKeyChange;

  /// The pressed key cannot be used, for a [reason] to show the user.
  const factory KeyChange.refused(String reason) = RefusedKeyChange;
}

/// Works out what changing a key does, without changing anything.
extension KeyChangesX on KeyBindings {
  /// Gives [command] the key [pressed], in the place of [replaced] when it
  /// still has that one.
  KeyChange change(Command command, KeyChord pressed, {KeyChord? replaced}) {
    final keys = command.keys as EditableKeys;
    final own = keys.defaults.firstWhereOrNull(pressed.sameAs);
    final chord = (own ?? pressed).alsoWith(keys.alsoWith);
    final current = editableChordsOf(command);
    if (current.any((held) => held != replaced && chord.overlaps(held))) {
      return KeyChange.refused(
        "You already use this shortcut for “${command.label}”.",
      );
    }
    if (own == null) {
      if (_whyRefused(command, pressed) case final reason?) {
        return KeyChange.refused(reason);
      }
    }
    for (final other in allCommands) {
      if (!command.worksAlongside(other)) continue;
      if (fixedChordsOf(other).any(chord.overlaps)) {
        return KeyChange.refused(
          "“${other.label}” needs this shortcut. Choose another.",
        );
      }
    }

    final next = _give(command, [
      for (final held in current)
        if (held == replaced) chord else held,
      if (!current.contains(replaced)) chord,
    ]);
    bool loses(Command other) =>
        !chordsOf(other).every(next.chordsOf(other).contains);
    // Commands that ask for a direction follow the direction keys, so naming
    // the direction says it all.
    final turned = allCommands.whereType<DirectionCommand>().any(loses);
    return KeyChange.possible(next, [
      for (final other in allCommands)
        if (other != command &&
            !(turned && other.keys is DirectionKeys) &&
            loses(other))
          other,
    ]);
  }

  /// Takes [chord] away from [command].
  KeyBindings without(Command command, KeyChord chord) =>
      _give(command, [...editableChordsOf(command)]..remove(chord));

  /// Gives [command] its default keys again, except those the user gave to
  /// another command.
  KeyBindings reset(Command command) => KeyBindings({
    for (final MapEntry(:key, :value) in custom.entries)
      if (key != command.id) key: value,
  });

  /// Makes [chords] the keys of [command]. Other commands the user chose keys
  /// for lose the ones among them; defaults give way by themselves.
  KeyBindings _give(Command command, List<KeyChord> chords) {
    final keys = command.keys as EditableKeys;
    final others = {
      for (final other in allCommands)
        if (other != command && isCustom(other))
          other.id: [
            for (final chord in editableChordsOf(other))
              if (!command.worksAlongside(other) || !chords.any(chord.overlaps))
                chord,
          ],
    };
    final asDefault = KeyBindings(others).editableChordsOf(command);
    return KeyBindings({
      ...others,
      if (asDefault.length != keys.defaults.length ||
          !setEquals(asDefault.toSet(), chords.toSet()))
        command.id: chords,
    });
  }

  static String? _whyRefused(Command command, KeyChord pressed) {
    if (command is DirectionCommand &&
        (pressed.primary ||
            pressed.control ||
            pressed.alt ||
            pressed.shift ||
            pressed.optionalShift)) {
      return "Press a single key. Other shortcuts combine it with Control, "
          "Alt or Shift.";
    }
    if (pressed.isKeptByBrowser) {
      return "Your browser or computer uses this shortcut. Try another.";
    }
    if (pressed.isKeptForText) {
      return "This shortcut is reserved for editing text. Try another.";
    }
    if (command.helpsTyping && pressed.writesText ||
        command.avoidsTyping && pressed.editsText) {
      return "You use this while typing, so hold "
          "${isApple ? "Command or Control" : "Control or Alt"} with the key.";
    }
    if (pressed.needsShift &&
        (command.keys as EditableKeys).alsoWith.contains(HeldKey.shift)) {
      return "Shift already changes how “${command.label}” works. Choose a key you "
          "can press without Shift.";
    }
    return null;
  }
}

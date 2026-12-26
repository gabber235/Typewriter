import "package:typewriter_panel/typewriter_panel.dart";

part "key_bindings.g.dart";

/// One key of a command, with the direction or number it stands for.
final class BoundChord {
  const BoundChord(this.chord, [this.argument]);

  final KeyChord chord;
  final Object? argument;
}

/// The keys every command has right now.
final class KeyBindings {
  const KeyBindings();

  /// The keys of [command], the most important first.
  List<KeyChord> chordsOf(Command command) => [
    for (final bound in boundChordsOf(command)) bound.chord,
  ];

  /// The keys of [command] with what each of them means.
  List<BoundChord> boundChordsOf(Command command) => switch (command.keys) {
    EditableKeys(:final defaults, :final always) => [
      for (final chord in [...defaults, ...always]) BoundChord(chord),
    ],
    FixedKeys(:final chords) => [for (final chord in chords) BoundChord(chord)],
    final DirectionKeys keys => _directions(command, keys),
    NumberKeys(:final primary, :final count) => [
      for (var index = 0; index < count; index++)
        BoundChord(
          KeyChord(
            LogicalKeyboardKey(LogicalKeyboardKey.digit1.keyId + index),
            primary: primary,
          ),
          index,
        ),
    ],
  };

  /// What [event] means for [command], or null when it is another key.
  BoundChord? read(Command command, KeyEvent event) =>
      boundChordsOf(command)
          .firstWhereOrNull((bound) => bound.chord.accepts(event));

  /// What a key hint shows for [command], one entry per way to press it.
  ///
  /// Direction keys that belong together share an entry.
  List<ShortcutActivator> hintsOf(Command command) {
    if (command case HeldCommand(:final key)) {
      return [SortedLogicalKeyActivator(key.shown)];
    }
    final chords = chordsOf(command);
    if (command.keys is! DirectionKeys) {
      return [for (final chord in chords) chord.shown];
    }
    final (arrows, letters) = (
      chords.where((chord) => _arrows.contains(chord.key)),
      chords.whereNot((chord) => _arrows.contains(chord.key)),
    );
    return [
      for (final group in [arrows, letters])
        if (group.isNotEmpty)
          SortedLogicalKeyActivator.fromList(
            {for (final chord in group) ...chord.shown.keys}.toList(),
          ),
    ];
  }

  static final _arrows = {
    LogicalKeyboardKey.arrowLeft,
    LogicalKeyboardKey.arrowDown,
    LogicalKeyboardKey.arrowUp,
    LogicalKeyboardKey.arrowRight,
  };

  /// Follows the direction keys, except where a combination already belongs to
  /// a command of its own. Control with K opens search outside Apple
  /// platforms, for example.
  List<BoundChord> _directions(Command command, DirectionKeys keys) {
    final taken = [
      for (final other in allCommands)
        if (other is! DirectionCommand && other.worksAlongside(command))
          if (other.keys case EditableKeys()) ...chordsOf(other),
    ];
    return [
      for (final direction in allCommands.whereType<DirectionCommand>())
        if (keys.includes(direction.direction))
          for (final chord in _directionChords(direction, keys))
            if (!taken.any(chord.overlaps))
              BoundChord(chord, direction.direction),
    ];
  }

  List<KeyChord> _directionChords(
    DirectionCommand direction,
    DirectionKeys keys,
  ) {
    final source = keys.arrowsOnly
        ? (direction.keys as EditableKeys).always
        : chordsOf(direction);
    return [
      for (final chord in source)
        KeyChord(
          chord.key,
          control: keys.control,
          alt: keys.alt,
          optionalShift: keys.optionalShift,
        ),
    ];
  }

  /// The commands that already answer [chord] at a moment [command] works too.
  ///
  /// Two keys that can both not be changed are designed to be shared, such as
  /// Page Up for scrolling and for a big step in a slider.
  List<Command> clashesOf(Command command, KeyChord chord) {
    final fixed = _isFixed(command, chord);
    return [
      for (final other in allCommands)
        if (command.worksAlongside(other) &&
            !_followsDirections(command, other) &&
            chordsOf(other).any(
              (taken) =>
                  chord.overlaps(taken) && !(fixed && _isFixed(other, taken)),
            ))
          other,
    ];
  }

  bool _isFixed(Command command, KeyChord chord) => switch (command.keys) {
    EditableKeys(:final always) => always.contains(chord),
    FixedKeys() || DirectionKeys() || NumberKeys() => true,
  };

  bool _followsDirections(Command a, Command b) =>
      a is DirectionCommand && b.keys is DirectionKeys ||
      b is DirectionCommand && a.keys is DirectionKeys;
}

/// The keys in use, for everything that installs or shows them.
@Riverpod(keepAlive: true)
KeyBindings keyBindings(Ref ref) => const KeyBindings();

/// The mode the panel is in, which decides whether a [ModeCommand] works.
///
/// The app overrides it with the current interaction mode through
/// appOverrides.
@riverpod
CommandMode activeCommandMode(Ref ref) => CommandMode.normal;

/// Reads fixed keys in widgets that handle key events themselves, such as a
/// color slider.
extension FixedCommandX on Command {
  /// What [event] means for this command, or null when it is another key.
  ///
  /// Only for commands whose keys the user cannot change.
  BoundChord? read(KeyEvent event) {
    assert(keys is! EditableKeys, "$id has keys the user may change.");
    return const KeyBindings().read(this, event);
  }

  /// Whether a key of this command is down right now.
  bool get isPressed => HardwareKeyboard.instance.logicalKeysPressed.any(
    (key) => const KeyBindings()
        .chordsOf(this)
        .any((chord) => chord.activators().any((own) => own.trigger == key)),
  );
}

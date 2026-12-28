import "package:typewriter_panel/typewriter_panel.dart";

part "key_bindings.g.dart";

/// One key of a command, with the direction or number it stands for.
final class BoundChord {
  const BoundChord(this.chord, [this.argument]);

  final KeyChord chord;
  final Object? argument;
}

/// The keys every command has right now.
///
/// A key the user chose counts before every default key: the default leaves its
/// command for as long as the choice stands. Only the choices are kept, so a
/// default returns by itself, and a default of a later version never clashes.
final class KeyBindings {
  KeyBindings([this.custom = const {}]);

  /// The keys the user chose, by [Command.id]. An empty list means no key.
  final Map<String, List<KeyChord>> custom;

  bool isCustom(Command command) => custom.containsKey(command.id);

  /// The keys of [command] the user may replace, without the ones that stay.
  List<KeyChord> editableChordsOf(Command command) => switch (command.keys) {
    final EditableKeys keys => switch (custom[command.id]) {
      final chosen? => keys.complete(chosen),
      null => _untaken(command, keys.complete(keys.defaults)),
    },
    _ => const [],
  };

  /// The [defaults] of [command] that no other command was given.
  List<KeyChord> _untaken(Command command, List<KeyChord> defaults) {
    if (custom.isEmpty) return defaults;
    final chosen = [
      for (final other in allCommands)
        if (custom[other.id] case final chords?
            when other.worksAlongside(command))
          if (other.keys case final EditableKeys keys) ...keys.complete(chords),
    ];
    return [
      for (final chord in defaults)
        if (!chosen.any(chord.overlaps)) chord,
    ];
  }

  /// The keys of [command], the most important first.
  List<KeyChord> chordsOf(Command command) => [
    for (final bound in boundChordsOf(command)) bound.chord,
  ];

  /// The keys of [command] with what each of them means.
  List<BoundChord> boundChordsOf(Command command) => switch (command.keys) {
    EditableKeys(:final always) => [
      for (final chord in [...editableChordsOf(command), ...always])
        BoundChord(chord),
    ],
    FixedKeys(:final chords) => [for (final chord in chords) BoundChord(chord)],
    final DirectionKeys keys => _directions[command] ??= List.unmodifiable(
      _findDirections(command, keys),
    ),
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
      chords.where((chord) => KeyBindings.arrows.contains(chord.key)),
      chords.whereNot((chord) => KeyBindings.arrows.contains(chord.key)),
    );
    return [
      for (final group in [arrows, letters])
        if (group.isNotEmpty)
          SortedLogicalKeyActivator.fromList(
            {for (final chord in group) ...chord.shown.keys}.toList(),
          ),
    ];
  }

  /// The arrow keys, which always mean a direction.
  static final arrows = {
    LogicalKeyboardKey.arrowLeft,
    LogicalKeyboardKey.arrowDown,
    LogicalKeyboardKey.arrowUp,
    LogicalKeyboardKey.arrowRight,
  };

  /// The direction keys found so far. Finding them compares the keys of all
  /// commands, and every context menu asks for them again whenever a person
  /// stops typing.
  final _directions = <Command, List<BoundChord>>{};

  /// Follows the direction keys, except where a combination already belongs to
  /// a command of its own or to the browser. Control with K opens search
  /// outside Apple platforms, for example.
  List<BoundChord> _findDirections(Command command, DirectionKeys keys) {
    final taken = [
      for (final other in allCommands)
        if (other is! DirectionCommand && other.worksAlongside(command))
          if (other.keys case EditableKeys()) ...chordsOf(other),
    ];
    return [
      for (final direction in allCommands.whereType<DirectionCommand>())
        if (keys.includes(direction.direction))
          for (final chord in _directionChords(direction, keys))
            if (!chord.isReserved && !taken.any(chord.overlaps))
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
          shift: keys.shift,
          optionalShift: keys.optionalShift,
        ),
    ];
  }

  /// The keys of [command] that nobody can take. Letters that stand for a
  /// direction are not among them: those make room for other commands.
  Iterable<KeyChord> fixedChordsOf(Command command) => switch (command.keys) {
    EditableKeys(:final always) => always,
    DirectionKeys() => chordsOf(
      command,
    ).where((chord) => arrows.contains(chord.key)),
    FixedKeys() || NumberKeys() => chordsOf(command),
  };
}

/// The keys in use, for everything that installs or shows them.
@Riverpod(keepAlive: true)
KeyBindings keyBindings(Ref ref) => KeyBindings(ref.watch(customKeysProvider));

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
  /// Only for commands whose keys the user cannot change. Read others with
  /// [readIn].
  BoundChord? read(KeyEvent event) {
    assert(switch (keys) {
      EditableKeys() || DirectionKeys(arrowsOnly: false) => false,
      _ => true,
    }, "$id has keys the user may change.");
    return KeyBindings().read(this, event);
  }

  /// What [event] means for this command with the keys it has right now.
  BoundChord? readIn(BuildContext context, KeyEvent event) =>
      ProviderScope.containerOf(
        context,
        listen: false,
      ).read(keyBindingsProvider).read(this, event);

  /// Whether a key of this command is down right now.
  bool get isPressed => HardwareKeyboard.instance.logicalKeysPressed.any(
    (key) => KeyBindings()
        .chordsOf(this)
        .any((chord) => chord.activators().any((own) => own.trigger == key)),
  );
}

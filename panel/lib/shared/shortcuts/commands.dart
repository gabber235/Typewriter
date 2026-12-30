import "package:typewriter_panel/typewriter_panel.dart";

/// Something a user can do with the keyboard.
///
/// Every command stands in [commandGroups], and that list is what gives it its
/// keys: a widget only says which command it answers and what then happens.
/// The shortcut overview, the key hints and the working keys all come from the
/// same command, so they cannot disagree.
sealed class Command {
  const Command({
    required this.id,
    required this.label,
    required this.description,
    required this.keys,
    this.intent,
    this.repeats = true,
    this.reach = CommandReach.item,
  });

  /// Never changes, since saved keys refer to it.
  final String id;
  final String label;

  /// What the command is for, in one or two plain sentences.
  final String description;
  final CommandKeys keys;

  /// The Flutter intent this command stands for, when Flutter's own widgets
  /// have to answer it. Other commands reach the action that
  /// offers them directly.
  final CommandFlutterIntent? intent;

  /// Whether holding the key runs the command again and again.
  final bool repeats;

  /// How close to what the user is doing the command is. The action row shows
  /// the closest commands first.
  final CommandReach reach;

  /// Whether both commands can answer at the same moment, so that they may not
  /// share a key.
  bool worksAlongside(Command other) {
    if (identical(this, other)) return false;
    final (mode, otherMode) = (_mode, other._mode);
    if (mode != null && otherMode != null && mode != otherMode) return false;
    // A command with a plain letter rests while the user types.
    if (mode == CommandMode.typing && !other.avoidsTyping) return false;
    if (otherMode == CommandMode.typing && !avoidsTyping) return false;
    return !placeExcludes(other);
  }

  /// Whether the user can never be where both commands work.
  bool placeExcludes(Command other) => switch ((_place, other._place)) {
    (final place?, final otherPlace?) => !place.overlaps(otherPlace),
    _ => false,
  };

  /// Whether typing could set this command off with a plain letter, as its
  /// default keys show by avoiding those.
  bool get avoidsTyping =>
      _place == CommandPlace.search ||
      switch (keys) {
        EditableKeys(:final defaults) => defaults.none(
          (chord) => chord.writesText,
        ),
        _ => false,
      };

  /// Whether it is there for somebody who types, so that a plain letter could
  /// never be its key. Every other command rests until they are done.
  bool get helpsTyping =>
      _place == CommandPlace.search ||
      _place == CommandPlace.formulaEditor ||
      _mode == CommandMode.typing ||
      intent?.intent is CancelIntent;

  CommandMode? get _mode => switch (this) {
    ModeCommand(:final mode) => mode,
    _ => null,
  };

  CommandPlace? get _place => switch (this) {
    ItemCommand(:final place) || EnterModeCommand(:final place) => place,
    _ => null,
  };
}

/// What a command is about, from the furthest to the closest to what the user
/// is doing.
enum CommandReach {
  /// The whole panel, the same on every page.
  everywhere,

  /// The page or the part of the screen the user is in.
  page,

  /// The item the user is on, or the selected items.
  item,

  /// What the user is in the middle of, such as moving an item.
  mode,
}

/// Works wherever the user is.
final class GlobalCommand extends Command {
  const GlobalCommand({
    required super.id,
    required super.label,
    required super.description,
    required super.keys,
    super.intent,
    super.reach,
  });
}

/// Works on the item the user is on, only in [place] when one is given.
final class ItemCommand extends Command {
  const ItemCommand({
    required super.id,
    required super.label,
    required super.description,
    required super.keys,
    this.place,
    super.intent,
    super.repeats,
    super.reach,
  });

  final CommandPlace? place;
}

/// Starts [mode].
final class EnterModeCommand extends Command {
  const EnterModeCommand({
    required this.mode,
    required super.id,
    required super.label,
    required super.description,
    required super.keys,
    this.place,
  });

  final CommandMode mode;
  final CommandPlace? place;
}

/// Works only while [mode] is on, whatever widget offers it.
final class ModeCommand extends Command {
  const ModeCommand({
    required this.mode,
    required super.id,
    required super.label,
    required super.description,
    required super.keys,
    super.repeats,
    CommandReach? reach,
  }) : super(
         reach:
             reach ??
             (mode == CommandMode.normal
                 ? CommandReach.everywhere
                 : CommandReach.mode),
       );

  final CommandMode mode;
}

/// Names the key for one direction. Commands with [DirectionKeys] follow it.
final class DirectionCommand extends Command {
  const DirectionCommand({
    required this.direction,
    required super.id,
    required super.label,
    required super.description,
    required super.keys,
  });

  final TraversalDirection direction;
}

/// The Flutter intent a [Command] stands for, with its static type, so a widget
/// can answer it the way Flutter looks it up.
///
/// Write the type out, as in `CommandFlutterIntent<ActivateIntent>`. Without it
/// Dart infers [Intent], which no action is looked up by.
final class CommandFlutterIntent<I extends Intent> {
  const CommandFlutterIntent(this.intent);

  final I intent;

  Type get type => I;

  Action<I> action(VoidCallback onInvoke) => CallbackAction<I>(
    onInvoke: (_) {
      onInvoke();
      return null;
    },
  );
}

/// Changes what a key or a click does while [key] is held.
final class HeldCommand extends Command {
  const HeldCommand({
    required this.key,
    required super.id,
    required super.label,
    required super.description,
  }) : super(keys: const FixedKeys([]));

  final HeldKey key;

  bool get isHeld => key.isHeld;
}

/// A key a [HeldCommand] listens to.
enum HeldKey {
  shift,
  primary,
  alt,
  space;

  bool get isHeld => switch (this) {
    alt => HardwareKeyboard.instance.isAltPressed,
    space => HardwareKeyboard.instance.isLogicalKeyPressed(
      LogicalKeyboardKey.space,
    ),
    shift => HardwareKeyboard.instance.isShiftPressed,
    // A browser reports a pinch on a trackpad as a scroll with Control.
    primary =>
      HardwareKeyboard.instance.isMetaPressed ||
          HardwareKeyboard.instance.isControlPressed,
  };

  LogicalKeyboardKey get shown => switch (this) {
    shift => LogicalKeyboardKey.shift,
    alt => LogicalKeyboardKey.alt,
    space => LogicalKeyboardKey.space,
    primary => isApple ? LogicalKeyboardKey.meta : LogicalKeyboardKey.control,
  };
}

/// The interaction modes commands belong to.
enum CommandMode { normal, typing, move, resize }

/// A part of the panel some commands are limited to. Commands of places that
/// never [overlaps] may share a key.
enum CommandPlace {
  list,
  board,
  timeline,
  search,
  sidePanel,
  picker,
  field,

  /// The bar over a page that a person looks back in time with. Its keys go
  /// before those of the page for as long as it is open, see
  /// [AnswersAnywhere].
  replay,

  /// The large editor of a formula, which covers the page it came from.
  formulaEditor,

  /// The tree of a book in the sidebar.
  outline,

  /// Everywhere inside a realm.
  realm,

  /// The cards a person chooses an organization from.
  organizations;

  /// Whether the user can be in both places at once, since one can hold the
  /// other. [RegisteredActionShortcuts] asserts this for every place that is
  /// really on screen.
  bool overlaps(CommandPlace other) =>
      this == other || _inside.contains(other) || other._inside.contains(this);

  Set<CommandPlace> get _inside => switch (this) {
    realm => {
      list,
      board,
      timeline,
      search,
      sidePanel,
      picker,
      field,
      outline,
      replay,
    },
    sidePanel => {list, board, timeline, search, picker, field, outline},
    outline => {list, search, field},
    list => {search, picker, field},
    picker => {field},
    search || formulaEditor => {field},
    board => {timeline, list},
    timeline || field || replay || organizations => const {},
  };
}

/// How a command gets its keys.
sealed class CommandKeys {
  const CommandKeys();
}

/// Keys the user may replace. The [always] keys stay beside them.
final class EditableKeys extends CommandKeys {
  const EditableKeys(
    this.defaults, {
    this.always = const [],
    this.alsoWith = const {},
  });

  final List<KeyChord> defaults;
  final List<KeyChord> always;

  /// Modifiers every key also works with, such as Shift for bigger steps.
  final Set<HeldKey> alsoWith;

  /// The [chords] with the modifiers they also work with.
  List<KeyChord> complete(List<KeyChord> chords) => [
    for (final chord in chords) chord.alsoWith(alsoWith),
  ];
}

/// Keys that are shown but cannot be changed.
final class FixedKeys extends CommandKeys {
  const FixedKeys(this.chords);

  final List<KeyChord> chords;
}

/// The four direction keys, together with the given modifiers.
///
/// They follow the keys of the [DirectionCommand]s, or only the arrows when
/// [arrowsOnly]. An [axis] leaves out the directions across it.
final class DirectionKeys extends CommandKeys {
  const DirectionKeys({
    this.control = false,
    this.alt = false,
    this.shift = false,
    this.optionalShift = false,
    this.arrowsOnly = false,
    this.axis,
  });

  final bool control;
  final bool alt;
  final bool shift;
  final bool optionalShift;
  final bool arrowsOnly;
  final Axis? axis;

  bool includes(TraversalDirection direction) => switch (direction) {
    TraversalDirection.up || TraversalDirection.down => axis != Axis.horizontal,
    TraversalDirection.left ||
    TraversalDirection.right => axis != Axis.vertical,
  };
}

/// The digits 1 to [count].
final class NumberKeys extends CommandKeys {
  const NumberKeys({this.primary = false, this.count = 9})
    : assert(count > 0 && count <= 9, "Only the digits 1 to 9 have a key.");

  final bool primary;

  /// The most choices there can be. The overview shows this many keys.
  final int count;
}

/// Commands shown together in the overview.
final class CommandGroup {
  const CommandGroup({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.sections,
  });

  final String title;

  /// When these commands help, in one sentence.
  final String subtitle;
  final IconData icon;
  final List<CommandSection> sections;

  Iterable<Command> get commands =>
      sections.expand((section) => section.commands);
}

/// The part of a [CommandGroup] that works in one place or for one thing. The
/// first one often has no [title], since that of the group says it all.
final class CommandSection {
  const CommandSection(this.commands, {this.title});

  final String? title;
  final List<Command> commands;
}

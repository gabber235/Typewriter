import "package:typewriter_panel/typewriter_panel.dart";

/// One key a user presses, with the modifiers held along with it.
///
/// [primary] is Command on Apple platforms and Control elsewhere, so one chord
/// serves every platform. [optionalShift] and [optionalPrimary] accept the key
/// with or without that modifier; the chord is still shown as one key.
@immutable
final class KeyChord {
  const KeyChord(
    this.key, {
    this.primary = false,
    this.control = false,
    this.alt = false,
    this.shift = false,
    this.optionalShift = false,
    this.optionalPrimary = false,
  });

  final LogicalKeyboardKey key;
  final bool primary;
  final bool control;
  final bool alt;
  final bool shift;
  final bool optionalShift;
  final bool optionalPrimary;

  /// The activators that answer to this chord, the one to show first.
  ///
  /// Keys that exist twice on a keyboard, such as Enter on the number pad, and
  /// the character Shift turns a key into, answer too.
  List<SingleActivator> activators({bool repeats = true}) => [
    for (final trigger in [key, ...?_twins[key]])
      for (final withPrimary in [primary, if (optionalPrimary) !primary])
        for (final withShift in [shift, if (optionalShift) !shift])
          SingleActivator(
            trigger,
            control: control || withPrimary && !isApple,
            meta: withPrimary && isApple,
            alt: alt,
            shift: withShift,
            includeRepeats: repeats,
          ),
    if (_beforeShift[key] case final trigger? when shift || optionalShift)
      SingleActivator(
        trigger,
        control: control || primary && !isApple,
        meta: primary && isApple,
        alt: alt,
        shift: true,
        includeRepeats: repeats,
      ),
  ];

  /// The keys a hint shows, modifiers first.
  SingleActivator get shown => activators().first;

  /// Whether [event] presses this chord right now.
  bool accepts(KeyEvent event) => activators().any(
    (activator) => activator.accepts(event, HardwareKeyboard.instance),
  );

  /// Whether one key press can mean both this chord and [other].
  bool overlaps(KeyChord other) => _presses.any(other._presses.contains);

  Set<(LogicalKeyboardKey, bool, bool, bool, bool)> get _presses => {
    for (final activator in activators())
      (
        activator.trigger,
        activator.control,
        activator.meta,
        activator.alt,
        activator.shift,
      ),
  };

  @override
  bool operator ==(Object other) =>
      other is KeyChord &&
      other.key == key &&
      other.primary == primary &&
      other.control == control &&
      other.alt == alt &&
      other.shift == shift &&
      other.optionalShift == optionalShift &&
      other.optionalPrimary == optionalPrimary;

  @override
  int get hashCode => Object.hash(
    key,
    primary,
    control,
    alt,
    shift,
    optionalShift,
    optionalPrimary,
  );

  @override
  String toString() => [
    if (primary) "Primary",
    if (control) "Control",
    if (alt) "Alt",
    if (shift) "Shift",
    key.keyLabel,
  ].join(" ");

  /// Windows reports the key as it is without Shift, next to a held Shift.
  static final _beforeShift = {
    LogicalKeyboardKey.question: LogicalKeyboardKey.slash,
  };

  static final _twins = <LogicalKeyboardKey, List<LogicalKeyboardKey>>{
    LogicalKeyboardKey.enter: [LogicalKeyboardKey.numpadEnter],
    LogicalKeyboardKey.equal: [LogicalKeyboardKey.numpadEqual],
    LogicalKeyboardKey.add: [LogicalKeyboardKey.numpadAdd],
    LogicalKeyboardKey.minus: [
      LogicalKeyboardKey.underscore,
      LogicalKeyboardKey.numpadSubtract,
    ],
    LogicalKeyboardKey.comma: [LogicalKeyboardKey.less],
    LogicalKeyboardKey.period: [LogicalKeyboardKey.greater],
    for (var digit = 0; digit <= 9; digit++)
      LogicalKeyboardKey(LogicalKeyboardKey.digit0.keyId + digit): [
        LogicalKeyboardKey(LogicalKeyboardKey.numpad0.keyId + digit),
      ],
  };
}

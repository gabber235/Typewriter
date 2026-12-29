import "package:typewriter_panel/typewriter_panel.dart";

extension CharacterKey on LogicalKeyboardKey {
  /// Whether this key stands for a character, rather than a name such as F10.
  ///
  /// Compares instead of masking with [LogicalKeyboardKey.planeMask], because
  /// `&` keeps only 32 bits in a browser and would call every key a character.
  bool get isCharacter => keyId <= LogicalKeyboardKey.valueMask;
}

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

  /// Reads what [toJson] wrote. Throws a [FormatException] for anything else.
  factory KeyChord.fromJson(Object? json) {
    if (json case {"key": final int key}) {
      bool has(String modifier) => json[modifier] == true;
      return KeyChord(
        LogicalKeyboardKey.findKeyByKeyId(key) ?? LogicalKeyboardKey(key),
        primary: has("primary"),
        control: has("control"),
        alt: has("alt"),
        shift: has("shift"),
        optionalShift: has("optionalShift"),
        optionalPrimary: has("optionalPrimary"),
      );
    }
    throw FormatException("Not a key", json);
  }

  /// The chord a user holds down when [event] arrives, or null while only
  /// modifiers are held. The Windows key belongs to the system, so it never
  /// makes a chord.
  static KeyChord? pressed(KeyEvent event) {
    final keyboard = HardwareKeyboard.instance;
    final digit = DigitActivator.digitOf(event);
    final twinOf = _mainOf[event.logicalKey];
    // Without Shift a colon or a brace is a key of its own on some keyboards.
    final key =
        digit ??
        (twinOf != null &&
                (keyboard.isShiftPressed || !event.logicalKey.isCharacter)
            ? twinOf
            : event.logicalKey);
    if (_modifiers.contains(key)) return null;
    if (!isApple && keyboard.isMetaPressed) return null;
    final control = keyboard.isControlPressed;
    // Shift is what makes a question mark out of a slash, so the question mark
    // is the whole key.
    final shifted = keyboard.isShiftPressed;
    final symbol =
        key == event.logicalKey && key.isCharacter && !_isLetterOrDigit(key);
    return KeyChord(
      key,
      primary: isApple ? keyboard.isMetaPressed : control,
      control: isApple && control,
      alt: keyboard.isAltPressed,
      shift: shifted && !symbol,
      optionalShift: shifted && symbol,
    );
  }

  Map<String, Object> toJson() => {
    "key": key.keyId,
    if (primary) "primary": true,
    if (control) "control": true,
    if (alt) "alt": true,
    if (shift) "shift": true,
    if (optionalShift) "optionalShift": true,
    if (optionalPrimary) "optionalPrimary": true,
  };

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

  /// The activators that listen to the keyboard. A digit goes by where its key
  /// is, since on some keyboards the digit itself takes Shift.
  List<ShortcutActivator> listeners({bool repeats = true}) => [
    for (final activator in activators(repeats: repeats))
      if (DigitActivator.isDigit(activator.trigger))
        DigitActivator(activator)
      else
        activator,
  ];

  /// The keys a hint shows, modifiers first.
  SingleActivator get shown => activators().first;

  /// Whether [event] presses this chord right now.
  bool accepts(KeyEvent event) => listeners().any(
    (activator) => activator.accepts(event, HardwareKeyboard.instance),
  );

  /// This chord, answering with or without the modifiers in [also] too.
  KeyChord alsoWith(Set<HeldKey> also) => KeyChord(
    key,
    primary: primary && !also.contains(HeldKey.primary),
    control: control,
    alt: alt,
    shift: shift && !also.contains(HeldKey.shift),
    optionalShift: optionalShift || also.contains(HeldKey.shift),
    optionalPrimary: optionalPrimary || also.contains(HeldKey.primary),
  );

  /// Whether this key puts a character in a text field.
  bool get writesText =>
      !primary &&
      !control &&
      !(alt && !isApple) &&
      (key.isCharacter || _numpadSymbols.contains(key));

  /// Whether this key erases text or moves through it.
  bool get editsText => !primary && !control && !alt && _textKeys.contains(key);

  bool get isTab => key == LogicalKeyboardKey.tab;

  /// Whether typing this key takes Shift, as a question mark does.
  bool get needsShift => optionalShift && !shift && _isShiftedSymbol(key);

  /// Whether exactly the same key presses mean this chord and [other].
  bool sameAs(KeyChord other) => setEquals(_presses, other._presses);

  /// Whether the browser, the computer or a text field needs this key.
  bool get isReserved => isKeptByBrowser || isKeptForText;

  /// Keys a web page never gets to see, or cannot keep from also doing what
  /// they do in the browser.
  bool get isKeptByBrowser =>
      _withPrimary &&
          ({
                LogicalKeyboardKey.keyN,
                LogicalKeyboardKey.keyT,
                LogicalKeyboardKey.keyW,
              }.contains(key) ||
              isApple &&
                  {
                    LogicalKeyboardKey.keyQ,
                    LogicalKeyboardKey.keyH,
                    LogicalKeyboardKey.keyM,
                    LogicalKeyboardKey.space,
                  }.contains(key)) ||
      key == LogicalKeyboardKey.f11 ||
      alt && key == LogicalKeyboardKey.f4;

  /// Keys for copying, pasting and undoing text.
  bool get isKeptForText =>
      _withPrimary &&
      {
        LogicalKeyboardKey.keyA,
        LogicalKeyboardKey.keyC,
        LogicalKeyboardKey.keyV,
        LogicalKeyboardKey.keyX,
        LogicalKeyboardKey.keyY,
        LogicalKeyboardKey.keyZ,
      }.contains(key);

  bool get _withPrimary => primary || control && !isApple;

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

  /// The name to read out, such as "Shift M".
  @override
  String toString() => [
    if (primary)
      if (isApple) "Command" else "Control",
    if (control) "Control",
    if (alt) "Alt",
    if (shift) "Shift",
    if (key == LogicalKeyboardKey.space) "Space" else key.keyLabel,
  ].join(" ");

  static bool _isLetterOrDigit(LogicalKeyboardKey key) =>
      RegExp(r"^[\p{L}\p{N}]$", unicode: true).hasMatch(key.keyLabel);

  static bool _isShiftedSymbol(LogicalKeyboardKey key) =>
      key.isCharacter && !_isLetterOrDigit(key);

  static final _numpadSymbols = {
    LogicalKeyboardKey.numpadMultiply,
    LogicalKeyboardKey.numpadDivide,
    LogicalKeyboardKey.numpadDecimal,
    LogicalKeyboardKey.numpadComma,
    LogicalKeyboardKey.numpadParenLeft,
    LogicalKeyboardKey.numpadParenRight,
  };

  static final _textKeys = {
    LogicalKeyboardKey.enter,
    LogicalKeyboardKey.backspace,
    LogicalKeyboardKey.delete,
    LogicalKeyboardKey.home,
    LogicalKeyboardKey.end,
  };

  static final _modifiers = {
    for (final modifier in [
      LogicalKeyboardKey.shift,
      LogicalKeyboardKey.control,
      LogicalKeyboardKey.alt,
      LogicalKeyboardKey.meta,
    ])
      ...LogicalKeyboardKey.expandSynonyms({modifier}),
    LogicalKeyboardKey.capsLock,
    LogicalKeyboardKey.fn,
    LogicalKeyboardKey.altGraph,
  };

  /// The key to show and store for each of its [_twins].
  static final _mainOf = {
    for (final MapEntry(key: main, value: twins) in _twins.entries)
      for (final twin in twins) twin: main,
  };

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
    LogicalKeyboardKey.semicolon: [LogicalKeyboardKey.colon],
    LogicalKeyboardKey.bracketLeft: [LogicalKeyboardKey.braceLeft],
    LogicalKeyboardKey.bracketRight: [LogicalKeyboardKey.braceRight],
    for (var digit = 0; digit <= 9; digit++)
      LogicalKeyboardKey(LogicalKeyboardKey.digit0.keyId + digit): [
        LogicalKeyboardKey(LogicalKeyboardKey.numpad0.keyId + digit),
      ],
  };
}

/// Answers to the key of a digit in the row above the letters, whatever that
/// key writes. A digit from anywhere else goes by what it writes.
@immutable
final class DigitActivator extends ShortcutActivator {
  const DigitActivator(this.shown);

  /// The digit with its modifiers.
  final SingleActivator shown;

  static final _row = {
    PhysicalKeyboardKey.digit0: LogicalKeyboardKey.digit0,
    PhysicalKeyboardKey.digit1: LogicalKeyboardKey.digit1,
    PhysicalKeyboardKey.digit2: LogicalKeyboardKey.digit2,
    PhysicalKeyboardKey.digit3: LogicalKeyboardKey.digit3,
    PhysicalKeyboardKey.digit4: LogicalKeyboardKey.digit4,
    PhysicalKeyboardKey.digit5: LogicalKeyboardKey.digit5,
    PhysicalKeyboardKey.digit6: LogicalKeyboardKey.digit6,
    PhysicalKeyboardKey.digit7: LogicalKeyboardKey.digit7,
    PhysicalKeyboardKey.digit8: LogicalKeyboardKey.digit8,
    PhysicalKeyboardKey.digit9: LogicalKeyboardKey.digit9,
  };

  static bool isDigit(LogicalKeyboardKey key) => _row.containsValue(key);

  /// The digit in whose place the pressed key is, or null for another key.
  static LogicalKeyboardKey? digitOf(KeyEvent event) => _row[event.physicalKey];

  /// Null lets Flutter ask for every key, since any may stand there.
  @override
  Iterable<LogicalKeyboardKey>? get triggers => null;

  @override
  bool accepts(KeyEvent event, HardwareKeyboard state) =>
      (event is KeyDownEvent ||
          shown.includeRepeats && event is KeyRepeatEvent) &&
      (digitOf(event) ?? event.logicalKey) == shown.trigger &&
      state.isShiftPressed == shown.shift &&
      state.isControlPressed == shown.control &&
      state.isAltPressed == shown.alt &&
      state.isMetaPressed == shown.meta;

  @override
  String debugDescribeKeys() => shown.debugDescribeKeys();

  @override
  bool operator ==(Object other) =>
      other is DigitActivator &&
      other.shown.trigger == shown.trigger &&
      other.shown.shift == shown.shift &&
      other.shown.control == shown.control &&
      other.shown.alt == shown.alt &&
      other.shown.meta == shown.meta &&
      other.shown.includeRepeats == shown.includeRepeats;

  @override
  int get hashCode => Object.hash(
    shown.trigger,
    shown.shift,
    shown.control,
    shown.alt,
    shown.meta,
    shown.includeRepeats,
  );
}

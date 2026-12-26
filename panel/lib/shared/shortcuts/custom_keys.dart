import "package:typewriter_panel/typewriter_panel.dart";

part "custom_keys.g.dart";

/// The storage of this device, which outlives a session.
@Riverpod(keepAlive: true)
LocalStorage deviceStorage(Ref ref) => localStorage;

/// The keys the user chose instead of the defaults, by [Command.id].
///
/// Only changed commands are kept, so the others follow new defaults.
// TODO: Keep this with the user's account once accounts can store settings.
@Riverpod(keepAlive: true)
class CustomKeys extends _$CustomKeys {
  static const storageKey = "keyboard_shortcuts";

  @override
  Map<String, List<KeyChord>> build() =>
      _decode(ref.watch(deviceStorageProvider).getItem(storageKey));

  /// Uses the keys of [bindings] from now on and keeps them on this device.
  void use(KeyBindings bindings) {
    state = bindings.custom;
    ref
        .read(deviceStorageProvider)
        .setItem(storageKey, jsonEncode(bindings.custom));
  }

  /// Gives every command its default keys again.
  void resetAll() => use(const KeyBindings());

  /// Leaves out what this version does not understand, such as a command that
  /// no longer exists, so that one bad entry never costs the other keys.
  static Map<String, List<KeyChord>> _decode(String? source) {
    final Object? json;
    try {
      json = jsonDecode(source ?? "{}");
    } on FormatException {
      return const {};
    }
    if (json is! Map<String, Object?>) return const {};
    final editable = {
      for (final command in allCommands)
        if (command.keys is EditableKeys) command.id,
    };
    return {
      for (final MapEntry(key: id, value: chords) in json.entries)
        if (editable.contains(id)) id: ?_chords(chords),
    };
  }

  static List<KeyChord>? _chords(Object? json) {
    if (json is! List) return null;
    try {
      return [for (final chord in json) KeyChord.fromJson(chord)];
    } on FormatException {
      return null;
    }
  }
}

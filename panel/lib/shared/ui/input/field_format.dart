import "package:typewriter_panel/typewriter_panel.dart";

/// How a [ValidatedTextField] writes a value as text and reads it back.
///
/// A kind of value that people type in more than one place gets a format of its
/// own, such as [DurationFormat]. [FieldFormat.by] makes one on the spot.
abstract class FieldFormat<T> {
  const FieldFormat();

  const factory FieldFormat.by({
    required T Function(String text) read,
    String Function(T value)? write,
    String? Function(T value)? check,
    String name,
    TextEntry entry,
  }) = _FieldFormatBy<T>;

  /// What the value is called in a sentence, such as "duration".
  String get name => "value";

  /// Shown while the field is empty.
  String get hint => "Enter a $name";

  /// How a person types it.
  TextEntry get entry => const TextEntry();

  String write(T value) => "$value";

  /// Reads [text], or throws a [FormatException] that says how to write it.
  T read(String text);

  /// Says why [value] cannot be used, or null.
  String? check(T value) => null;

  /// Says in full what the text stands for while a person types, such as
  /// "1 day, 12 hours" for "36h".
  String? explain(T value) => null;

  /// Whether the arrows up and down change the value while a person types.
  bool get steps => false;

  /// The text with the part at the cursor [by] higher, or null where there is
  /// nothing to change.
  TextEditingValue? step(TextEditingValue text, int by) => null;
}

class _FieldFormatBy<T> extends FieldFormat<T> {
  const _FieldFormatBy({
    required this._read,
    this._write,
    this._check,
    this.name = "value",
    this.entry = const TextEntry(),
  });

  final T Function(String text) _read;
  final String Function(T value)? _write;
  final String? Function(T value)? _check;

  @override
  final String name;

  @override
  final TextEntry entry;

  @override
  String write(T value) => _write?.call(value) ?? super.write(value);

  @override
  T read(String text) => _read(text);

  @override
  String? check(T value) => _check?.call(value);
}

import "package:typewriter_panel/typewriter_panel.dart";

/// String transformations used for authored names and display labels.
extension StringX on String {
  String titleCase() {
    if (isEmpty) return this;
    return Casing.titleCase(this);
  }

  /// The words of a name from code the way a person writes them in a sentence,
  /// such as `spawnLocation` as "Spawn location". Names in capitals stay so.
  String sentenceCase() => (contains(" ") ? this : titleCase())
      .split(" ")
      .mapIndexed(
        (index, word) =>
            index == 0 || word.length > 1 && word == word.toUpperCase()
            ? word
            : word.toLowerCase(),
      )
      .join(" ");

  String snakeCase() {
    if (isEmpty) return this;
    return Casing.snakeCase(this);
  }

  String get formatted {
    if (isEmpty) return this;
    return split(".").map(Casing.titleCase).join(" | ").titleCase();
  }

  String? get nullIfEmpty => isEmpty ? null : this;

  /// Replaces [prefix] only when it occurs at the start of this string.
  String replacePrefix(
    String prefix,
    String replacement, {
    bool caseSensitive = true,
  }) {
    if (caseSensitive && !startsWith(prefix)) return this;
    if (!caseSensitive && !toLowerCase().startsWith(prefix.toLowerCase())) {
      return this;
    }
    return replaceRange(0, prefix.length, replacement);
  }

  /// Replaces [suffix] only when it occurs at the end of this string.
  String replaceSuffix(String suffix, String replacement) {
    if (!endsWith(suffix)) return this;
    return replaceRange(length - suffix.length, length, replacement);
  }
}

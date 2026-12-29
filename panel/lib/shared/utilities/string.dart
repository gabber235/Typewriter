import "package:typewriter_panel/typewriter_panel.dart";

/// String transformations used for authored names and display labels.
extension StringX on String {
  String titleCase() {
    if (isEmpty) return this;
    return Casing.titleCase(this);
  }

  /// A name out of the game as a person says it: "Night vision" for
  /// `minecraft:night_vision`, and "Oil lamp (harbour)" for what comes from
  /// somewhere else. Any other text stays as it is.
  String get plainKey {
    final key = RegExp(r"^([a-z0-9_.-]+):([a-z0-9_.-]+)$").firstMatch(this);
    if (key == null) return this;
    final name = key[2]!.replaceAll(RegExp("[_.-]+"), " ").trim();
    if (name.isEmpty) return this;
    final words = "${name.substring(0, 1).toUpperCase()}${name.substring(1)}";
    return key[1] == "minecraft" ? words : "$words (${key[1]})";
  }

  /// The text without the tags that style it, such as `<gold>`.
  String get withoutMarkup =>
      replaceAll(RegExp("</?[a-z#!?][^<>]*>", caseSensitive: false), "");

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

  /// A name that is written for the game, such as `harbour_master.first_talk`,
  /// as people read it: `Harbour master | First talk`. Every other name stays
  /// as it is.
  String get readable => _written.hasMatch(this)
      ? split(".")
            .map((part) => part.replaceAll("_", " ").trim())
            .where((part) => part.isNotEmpty)
            .map((part) => part[0].toUpperCase() + part.substring(1))
            .join(" | ")
      : this;

  static final _written = RegExp(r"^[a-z][a-z0-9_]*(\.[a-z0-9_]+)*$");

  /// The name of a kind of thing within a sentence or on a button, such as the
  /// `event entry` of "New event entry". Names in capitals, such as NPC, stay.
  String get inSentence => replaceAllMapped(
    RegExp(r"(?<!\p{L})\p{Lu}(?=\p{Ll})", unicode: true),
    (first) => first[0]!.toLowerCase(),
  );

  /// This name, cut in its middle until it [fits]. Names that belong together
  /// start the same, so the end is what tells them apart: its last word stays
  /// whole where it can.
  String shortened(bool Function(String shown) fits) {
    if (fits(this)) return this;
    final letters = characters;
    final last =
        letters.length - letters.takeLastWhile((it) => it != " ").length;
    String cut(int kept) {
      final word = letters.length - last;
      final whole = last > 0 && word <= kept - 2;
      final tail = whole ? word : kept ~/ 2;
      final head = letters.take(kept - tail).toString().trimRight();
      return "$head…${whole ? " " : ""}"
          "${letters.takeLast(tail).toString().trimLeft()}";
    }

    var fitting = 2;
    var tooLong = letters.length;
    while (tooLong - fitting > 1) {
      final middle = (fitting + tooLong) ~/ 2;
      fits(cut(middle)) ? fitting = middle : tooLong = middle;
    }
    return tooLong <= 2 ? this : cut(fitting);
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

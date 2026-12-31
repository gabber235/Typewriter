import "package:typewriter_panel/typewriter_panel.dart";

/// Text to write with places to fill in, each written as `<name>`. The first
/// one is selected, and the next one after it once a person is done there.
final class FormulaSnippet {
  const FormulaSnippet({
    required this.label,
    required this.words,
    required this.about,
    required this.template,
    this.startsLine = false,
  });

  final String label;

  /// What a person may start typing to mean it.
  final List<String> words;
  final String about;
  final String template;

  /// Whether it can only stand at the start of a line.
  final bool startsLine;

  static final _place = RegExp("<([a-z ]+)>");

  /// What it writes, and where its places are in that.
  ({String text, List<TextRange> places}) get written {
    final text = StringBuffer();
    final places = <TextRange>[];
    var from = 0;
    for (final match in _place.allMatches(template)) {
      text.write(template.substring(from, match.start));
      final start = text.length;
      text.write(match[1]);
      places.add(TextRange(start: start, end: text.length));
      from = match.end;
    }
    text.write(template.substring(from));
    return (text: "$text", places: places);
  }

  /// Those that begin with [word] where a value can stand.
  static Iterable<FormulaSnippet> matching(String word) {
    final typed = word.toLowerCase();
    return typed.isEmpty
        ? const []
        : _all.where(
            (snippet) => snippet.words.any((word) => word.startsWith(typed)),
          );
  }

  static const _all = [
    FormulaSnippet(
      label: "if … else",
      words: ["if", "else"],
      about: "One value when something is true, and another when it is not.",
      template: "if (<condition>) <value> else <other>",
    ),
    FormulaSnippet(
      label: "if let … else",
      words: ["if", "let"],
      about:
          "Uses a value when it is there, and something else when it is not.",
      template: "if let <name> = <value> { <result> } else { <other> }",
    ),
    FormulaSnippet(
      label: "when … else",
      words: ["when"],
      about: "Chooses a value by going past cases, top to bottom.",
      template: "when (<value>) {\n  <case> -> <result>\n  else -> <other>\n}",
    ),
    FormulaSnippet(
      label: "let",
      words: ["let"],
      about: "Gives a value a name, to use on the lines below.",
      template: "let <name> = <value>\n",
      startsLine: true,
    ),
    FormulaSnippet(
      label: "text with a value",
      words: ["text", "template"],
      about: "Text with something from the game in the middle.",
      template: r'"<text> ${<value>}"',
    ),
  ];
}

import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// What stands at one place of a formula, in words for the person who reads
/// it.
final class FormulaMeaning {
  const FormulaMeaning({
    required this.at,
    required this.ink,
    this.type,
    this.from,
    this.about,
  });

  /// The part it is about.
  final TextRange at;
  final FormulaInk ink;

  /// The type of the value it gives, or null when it gives none by itself.
  final String? type;

  /// The entry the value comes from.
  final String? from;

  /// What a sign or word of the language does.
  final String? about;

  /// What stands at [offset] of [reading], whose [parts] give what the Realm
  /// says. Null where nothing stands, such as in a comment.
  static FormulaMeaning? of(
    FormulaReading reading,
    int offset, {
    Iterable<skir.FormulaTextPart> parts = const [],
  }) {
    bool on(int start, int end) => start <= offset && offset < end;
    final span =
        reading.inks.firstWhereOrNull((ink) => on(ink.start, ink.end)) ??
        reading.inks.lastWhereOrNull((ink) => ink.end == offset);
    if (span == null || span.ink == FormulaInk.comment) return null;
    final written = reading.source.substring(span.start, span.end);
    final about = switch (span.ink) {
      FormulaInk.keyword ||
      FormulaInk.constant ||
      FormulaInk.operator => formulaWords[written],
      FormulaInk.hole => "Puts a value in the text.",
      FormulaInk.format => "How the value before it is written in the text.",
      FormulaInk.escape => _escapes[written.substring(1, 2)],
      FormulaInk.argument => "The name of the argument this value is for.",
      FormulaInk.local => "A name this formula gives by itself.",
      _ => null,
    };
    bool holds(skir.FormulaTextPart part) =>
        part.span.start <= span.start &&
        span.end <= part.span.end &&
        part.span.end <= reading.source.length;
    // A bracket belongs to what it is around, and says nothing by itself.
    if (span.ink == FormulaInk.bracket && about == null) return null;
    final part = parts
        .where(holds)
        .sortedBy<num>((part) => part.span.end - part.span.start)
        .firstOrNull;
    if (part == null && about == null) return null;
    final whole =
        part != null &&
        switch (span.ink) {
          // These stand for all of what they are part of.
          FormulaInk.operator || FormulaInk.text => true,
          _ => false,
        };
    return FormulaMeaning(
      at: whole
          ? TextRange(start: part.span.start, end: part.span.end)
          : TextRange(start: span.start, end: span.end),
      ink: span.ink,
      type: switch (span.ink) {
        FormulaInk.keyword ||
        FormulaInk.hole ||
        FormulaInk.format ||
        FormulaInk.escape ||
        FormulaInk.argument => null,
        _ => part?.type,
      },
      from: part?.from,
      about: about,
    );
  }

  static const _escapes = {
    "n": "Starts a new line in the text.",
    "t": "A wide space in the text.",
    '"': "A quote in the text, without ending it.",
    r"$": "A dollar sign in the text, without a value after it.",
    r"\": "A backslash in the text.",
    "u": "A character by its number.",
  };
}

/// What the words and signs of the language do.
const formulaWords = {
  "let": "Gives a value a name, to use on the lines below.",
  "if": "Gives one value when something is true, and another when it is not.",
  "else": "What to give when nothing before it fits.",
  "when":
      "Goes past the cases from top to bottom and gives the first that fits.",
  "is": "Whether the value is of this kind.",
  "!is": "Whether the value is of another kind.",
  "in": "Whether the value is in this list or range.",
  "!in": "Whether the value is not in this list or range.",
  "as": "Reads the value as this kind, and fails when it is another.",
  "as?": "Reads the value as this kind, or gives nothing when it is another.",
  "and": "True when both sides are true.",
  "&&": "True when both sides are true.",
  "or": "True when one of the sides is true.",
  "||": "True when one of the sides is true.",
  "not": "Turns true into false, and false into true.",
  "!": "Turns true into false, and false into true.",
  "true": "Yes. The other one is false.",
  "false": "No. The other one is true.",
  "null": "Nothing, where a value can be missing.",
  "+": "Adds the right side to the left side.",
  "-": "Takes the right side away from the left side.",
  "*": "Multiplies both sides.",
  "/": "Divides the left side by the right side.",
  "%": "What is left after dividing the left side by the right side.",
  "==": "Whether both sides are the same.",
  "!=": "Whether the sides differ.",
  "<": "Whether the left side is smaller.",
  "<=": "Whether the left side is smaller or the same.",
  ">": "Whether the left side is larger.",
  ">=": "Whether the left side is larger or the same.",
  "..": "Every whole number from the left side up to the right side.",
  "?.": "Reads this only when there is something to read it from.",
  "?:": "Gives the right side when the left side has no value.",
  "?": "Gives the first value when it is true, and the one after : when not.",
  "->": "What stands after it is given.",
  "=": "Gives this to the name before it.",
  "+=": "Adds this to what is stored.",
  "-=": "Takes this away from what is stored.",
  "*=": "Multiplies what is stored by this.",
  "/=": "Divides what is stored by this.",
  "?=": "Stores this only when nothing is stored yet.",
};

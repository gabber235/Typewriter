import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

const _gold = Color(0xffffaa00);
const _red = Color(0xffff5555);

final _markup = skir.TextMarkup(
  tags: [
    for (final (name, look) in [
      ("gold", skir.MarkupLook.wrapColor(0xffffaa00)),
      ("red", skir.MarkupLook.wrapColor(0xffff5555)),
      ("color", skir.MarkupLook.givenColors),
      ("gradient", skir.MarkupLook.givenColors),
      ("bold", skir.MarkupLook.bold),
      ("reset", skir.MarkupLook.plain),
      ("click", skir.MarkupLook.unseen),
    ])
      skir.MarkupTag(name: name, look: look),
  ],
);

/// What a person sees of [text]: each piece with its look, where null is a tag.
List<(String, MarkedLook?)> _read(String text, {List<TextRange>? parts}) => [
  for (final span in _markup.spansOf(text, parts: parts))
    (text.substring(span.start, span.end), span.look),
];

void main() {
  test("text looks like every tag around it", () {
    expect(_read("Mind the <gold>third <bold>step</bold></gold>!"), const [
      ("<gold>", null),
      ("third ", MarkedLook(color: _gold)),
      ("<bold>", null),
      ("step", MarkedLook(color: _gold, bold: true)),
      ("</bold>", null),
      ("</gold>", null),
    ]);
  });

  test("a tag that is still open counts up to the end, or to a reset", () {
    expect(_read("<red>Stop<reset> please"), const [
      ("<red>", null),
      ("Stop", MarkedLook(color: _red)),
      ("<reset>", null),
    ]);
    expect(_read("<red>Stop").last, const ("Stop", MarkedLook(color: _red)));
  });

  test("a color can be written as its digits or after the name", () {
    for (final tag in ["<#ff5555>", "<color:red>", "<color:#FF5555>"]) {
      expect(_read("${tag}x").last, const ("x", MarkedLook(color: _red)));
    }
  });

  test("several colors blend from the first letter to the last", () {
    final letters = _read("<gradient:#000000:#0000ff>abc</gradient>");
    expect(letters[1].$2!.color, const Color(0xff000000));
    expect(letters[3].$2!.color, const Color(0xff0000ff));
    expect(letters[2].$2!.color!.b, closeTo(0.5, 0.01));
  });

  test("what is no tag stays text", () {
    for (final text in ["1 < 2", "<glod>x", "a</red>", r"\<red>x"]) {
      expect(_read(text), isEmpty, reason: text);
    }
    expect(_read("<click:run_command:'/spawn'>x"), const [
      ("<click:run_command:'/spawn'>", null),
    ]);
  });

  test("a tag goes on behind a value in a template", () {
    const formula = r'"<gold>Hi ${player.name}!"';
    final parts = FormulaReading.of(formula).texts.single;
    expect(_read(formula, parts: parts), const [
      ("<gold>", null),
      ("Hi ", MarkedLook(color: _gold)),
      ("!", MarkedLook(color: _gold)),
    ]);
  });
}

import "dart:io";

import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";

String _written(
  String kind,
  int start,
  int end,
  String text,
  Iterable<String> children,
) {
  final said = text.isEmpty ? kind : "$kind(${jsonEncode(text)})";
  final inner = children.isEmpty ? "" : "[${children.join(" ")}]";
  return "$said@$start-$end$inner";
}

/// [token] as the shared file writes it, with the Realm's name of its kind.
String _token(FormulaToken token) {
  final name = token.kind.keyword ?? token.kind.name;
  return _written(
    name[0].toUpperCase() + name.substring(1),
    token.start,
    token.end,
    token.text,
    [
      for (final piece in token.pieces)
        switch (piece) {
          FormulaChars(:final text) => _written(
            "Chars",
            piece.start,
            piece.end,
            text,
            const [],
          ),
          FormulaHole(:final tokens, :final format) => _written(
            "Hole",
            piece.start,
            piece.end,
            format ?? "",
            tokens.map(_token),
          ),
        },
    ],
  );
}

/// The Realm reads the same file in `SyntaxConformanceTest.kt`.
void main() {
  final file = File(
    "../skir-src/editor/v1/fixtures/formula_syntax_conformance.json",
  );
  final cases = (jsonDecode(file.readAsStringSync()) as List)
      .cast<Map<String, Object?>>();

  for (final (index, item) in cases.indexed) {
    final source = item["source"]! as String;
    final short = source.length > 60 ? source.substring(0, 60) : source;
    test("$index: the panel reads ${jsonEncode(short)} as the Realm does", () {
      final parsed = ParsedFormula(
        source,
        grammar: FormulaGrammar.values.byName(item["grammar"]! as String),
      );
      expect(parsed.tokens.map(_token).join(" "), item["tokens"]);
      expect("${parsed.root}", item["tree"]);
      expect([
        for (final problem in parsed.problems)
          "${problem.start}-${problem.end}: ${problem.message}",
      ], item["problems"]);
    });
  }
}

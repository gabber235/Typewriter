import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// What a Realm says about formulas in the harbour town of the example content,
/// for the player Ada who is followed. It knows the names below and nothing of
/// the rest of the language, which the panel reads by itself.
final class HarbourFormulas {
  const HarbourFormulas();

  FormulaHelp get help =>
      FormulaHelp(complete: _complete, explain: _explain, watch: _watch);

  static const template = r'"Thanks for the ${amount} iron, ${player.name}!"';

  static const mistake = "keeper_rewrad * 2";

  static const long = """
// The keeper pays more when the sea is rough
let base = keeper_reward + player.level * 2
let bonus = if (weather == Weather.Storm) { base / 2 } else { 0 }
let known = visits > 3 && !player.sneaking

if (coins >= 100) {
  // Rich players help the harbour
  max(base - 10, 5)
} else if (known) {
  base + bonus
} else {
  round(base * 0.8)
}""";

  static const _names = {
    "amount": _Named("Int", from: "sell_iron", now: "12"),
    "coins": _Named("Int", from: "coins", now: "65"),
    "keeper_reward": _Named("Int", from: "keeper_reward", now: "40"),
    "player": _Named("Player", from: "steps_ashore", now: "Ada"),
    "visits": _Named("Int", from: "visits", now: "4"),
    "weather": _Named("Weather", from: "weather", now: "Storm"),
    "Weather": _Named(null, kind: skir.FormulaCompletionKind.type),
    "max": _Named(
      "(first: Int, second: Int) -> Int",
      kind: skir.FormulaCompletionKind.function,
    ),
    "min": _Named(
      "(first: Int, second: Int) -> Int",
      kind: skir.FormulaCompletionKind.function,
    ),
    "random": _Named(
      "(from: Int, to: Int) -> Int",
      kind: skir.FormulaCompletionKind.function,
    ),
    "round": _Named(
      "(value: Decimal, places: Int) -> Decimal",
      kind: skir.FormulaCompletionKind.function,
    ),
    "if": _Named(null, kind: skir.FormulaCompletionKind.keyword),
    "let": _Named(null, kind: skir.FormulaCompletionKind.keyword),
    "when": _Named(null, kind: skir.FormulaCompletionKind.keyword),
  };

  static const _members = {
    "player": {
      "name": _Named("String", now: "Ada"),
      "level": _Named("Int", now: "7"),
      "health": _Named("Double", now: "18.5"),
      "sneaking": _Named("Boolean", now: "false"),
      "world": _Named("World", now: "harbour"),
    },
    "Weather": {
      "Calm": _Named("Weather"),
      "Fog": _Named("Weather"),
      "Storm": _Named("Weather"),
    },
  };

  static final _word = RegExp(r"(?:(\w+)\.)?(\w*)$");
  static final _own = RegExp(r"\blet\s+(\w+)");

  Future<List<skir.FormulaCompletion>> _complete(
    String source,
    int caret,
  ) async {
    final before = _word.firstMatch(source.substring(0, caret))!;
    final owner = before[1];
    final word = before[2]!.toLowerCase();
    final offers = owner == null
        ? {
            for (final own in _own.allMatches(source))
              if (own.end < caret) own[1]!: const _Named("Int"),
            ..._names,
          }
        : _members[owner] ?? const <String, _Named>{};
    return [
      for (final MapEntry(key: name, value: named) in offers.entries)
        if (name.toLowerCase().contains(word))
          skir.FormulaCompletion(
            label: name,
            kind: named.kind,
            detail: named.detail,
            insert: name,
            replace: skir.FormulaTextSpan(
              start: caret - before[2]!.length,
              end: caret,
            ),
          ),
    ];
  }

  Future<skir.FormulaExplanation> _explain(String source) async {
    final own = {for (final own in _own.allMatches(source)) own[1]!};
    final parts = <skir.FormulaTextPart>[
      if (source.trim().isNotEmpty)
        skir.FormulaTextPart(
          span: skir.FormulaTextSpan(start: 0, end: source.length),
          type: _gives(source),
          from: null,
        ),
    ];
    final problems = <skir.FormulaTextProblem>[];
    for (final span in FormulaReading.of(source).inks) {
      final name = source.substring(span.start, span.end);
      final at = skir.FormulaTextSpan(start: span.start, end: span.end);
      final named = switch (span.ink) {
        FormulaInk.member =>
          _members.values.map((members) => members[name]).nonNulls.firstOrNull,
        FormulaInk.local => const _Named("Int"),
        FormulaInk.name ||
        FormulaInk.type ||
        FormulaInk.function => _names[name],
        _ => null,
      };
      if (named?.type case final type?) {
        parts.add(
          skir.FormulaTextPart(span: at, type: type, from: named!.from),
        );
      }
      if (named == null && span.ink == FormulaInk.name && !own.contains(name)) {
        problems.add(
          skir.FormulaTextProblem(
            span: at,
            code: "formula_unknown_name",
            message: "Nothing here is called `$name`",
          ),
        );
      }
    }
    return skir.FormulaExplanation(problems: problems, parts: parts);
  }

  String _gives(String source) {
    final text = source.trim();
    if (text.startsWith('"')) return "String";
    return RegExp(r"^[^{]*(==|>=|<=|&&|\|\|)[^{]*$").hasMatch(text)
        ? "Boolean"
        : "Int";
  }

  Future<String?> _watch(String source, TextRange part) async {
    final name = part.textInside(source);
    return _names[name]?.now ??
        _members.values
            .map((members) => members[name]?.now)
            .nonNulls
            .firstOrNull;
  }
}

final class _Named {
  const _Named(
    this.detail, {
    this.kind = skir.FormulaCompletionKind.value,
    this.from,
    this.now,
  });

  final String? detail;
  final skir.FormulaCompletionKind kind;
  final String? from;
  final String? now;

  String? get type => kind == skir.FormulaCompletionKind.function
      ? detail?.split("-> ").last
      : detail;
}

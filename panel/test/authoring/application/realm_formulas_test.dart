import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  final completion = skir.FormulaCompletion(
    label: "bounty",
    kind: skir.FormulaCompletionKind.value,
    detail: "Int",
    insert: "bounty",
    replace: skir.FormulaTextSpan(start: 0, end: 4),
    about: null,
  );
  final stale = skir.CompleteFormulaResponse.createStaleObservationError(
    actual: skir.AuthoringObservationId(value: "newer"),
  );
  final offered = skir.CompleteFormulaResponse.createCompletions(
    items: [completion],
  );

  /// What a creator is offered when the Realm gives
  /// [answers], and what it was asked.
  Future<(List<skir.FormulaCompletion>, List<skir.CompleteFormulaRequest>)>
  completing(List<skir.CompleteFormulaResponse> answers) async {
    final goblin = tag("Goblin");
    final world = testWorld([
      signedIn(ada, organization: acme),
      realm(tags: [goblin]),
    ]);
    final editing = await world.openRealmEditing();
    final asked = <skir.CompleteFormulaRequest>[];
    final entries = await completeRealmFormula(
      editing: editing,
      complete: (request) async {
        asked.add(request);
        return answers[asked.length - 1];
      },
      at: authoredFieldLocation(goblin.tagId, ["name"]),
      source: "boun",
      caret: 4,
    );
    return (entries, asked);
  }

  test(
    "a refused observation is refreshed and asked about once more",
    () async {
      final (entries, asked) = await completing([stale, offered]);

      expect(entries, [completion]);
      expect(asked, hasLength(2));
      expect(asked.map((request) => (request.source, request.caret)).toSet(), {
        ("boun", 4),
      });
    },
  );

  test("nothing is offered while the saved state keeps changing", () async {
    final (entries, asked) = await completing([stale, stale, offered]);

    expect(entries, isEmpty);
    expect(asked, hasLength(2));
  });

  test("a place that takes no formula offers nothing", () async {
    final (entries, _) = await completing([
      skir.CompleteFormulaResponse.createInvalidError(diagnostics: const []),
    ]);

    expect(entries, isEmpty);
  });

  /// What a creator reads when the Realm gives [answers], and what it was
  /// asked.
  Future<(skir.FormulaDisplay?, List<skir.DisplayFormulaRequest>)> displaying(
    List<skir.DisplayFormulaResponse> answers,
  ) async {
    final goblin = tag("Goblin");
    final world = testWorld([
      signedIn(ada, organization: acme),
      realm(tags: [goblin]),
    ]);
    final editing = await world.openRealmEditing();
    final asked = <skir.DisplayFormulaRequest>[];
    final text = await displayRealmFormula(
      editing: editing,
      display: (request) async {
        asked.add(request);
        return answers[asked.length - 1];
      },
      at: authoredFieldLocation(goblin.tagId, ["name"]),
    );
    return (text, asked);
  }

  final refused = skir.DisplayFormulaResponse.createStaleObservationError(
    actual: skir.AuthoringObservationId(value: "newer"),
  );
  final shown = skir.DisplayFormulaResponse.createDisplay(
    text: "bounty + 1",
    names: const [],
  );

  test("a display is asked for once more after a refusal", () async {
    final (text, asked) = await displaying([refused, shown]);

    expect(text?.text, "bounty + 1");
    expect(asked, hasLength(2));
  });

  test("a display is unknown while the saved state keeps changing", () async {
    final (text, asked) = await displaying([refused, refused, shown]);

    expect(text, isNull);
    expect(asked, hasLength(2));
  });

  test("an explanation is asked for once more after a refusal, and says "
      "nothing while the saved state keeps changing", () async {
    final goblin = tag("Goblin");
    final world = testWorld([
      signedIn(ada, organization: acme),
      realm(tags: [goblin]),
    ]);
    final editing = await world.openRealmEditing();
    final refused = skir.ExplainFormulaResponse.createStaleObservationError(
      actual: skir.AuthoringObservationId(value: "newer"),
    );
    final known = skir.FormulaExplanation(
      problems: [
        skir.FormulaTextProblem(
          span: skir.FormulaTextSpan(start: 0, end: 4),
          code: "formula_unknown_name",
          message: "`boun` is unknown",
          needsInput: false,
        ),
      ],
      parts: const [],
      notes: const [],
    );
    Future<skir.FormulaExplanation> explaining(
      List<skir.ExplainFormulaResponse> answers,
    ) {
      final left = [...answers];
      return explainRealmFormula(
        editing: editing,
        explain: (_) async => left.removeAt(0),
        at: authoredFieldLocation(goblin.tagId, ["name"]),
        source: "boun",
      );
    }

    final explained = skir.ExplainFormulaResponse.wrapExplanation(known);
    expect(await explaining([refused, explained]), known);
    expect(
      await explaining([refused, refused, explained]),
      skir.FormulaExplanation.defaultInstance,
    );
  });
}

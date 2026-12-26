import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

final _formula = valueAt("reward", ["amount", "formula"]);
final _source = valueAt("reward", ["amount", "formula", "source"]);

/// The one reference a saved formula keeps, to what it calls `base_reward`.
final _references = formulaReferences({(0, 11): "base"});

/// The inspected amount, saved as `base_reward + 1`, in a Realm that calls
/// what it reads [name] now.
final class _Amount {
  _Amount(this.panel, this.workspace);

  static Future<_Amount> show(
    WidgetTester tester, {
    String? name = "bounty",
    skir.DataValue? references,
  }) async {
    final panel = await tester.pumpPanel(
      adaServing(
        computedReward(
          "base_reward + 1",
          references: references ?? _references,
        ),
      ),
    );
    final realm = panel.world.requireRealm;
    if (name != null) realm.answerDisplayFormula = _calling(name);
    final workspace = await panel.openEditing();
    await panel.showAbove(
      Scaffold(
        body: SingleChildScrollView(
          child: AuthoredResourceInspection(
            resource: _formula.resource,
            workspace: workspace,
            commands: realm.commands,
            commitPolicy: EditorCommitPolicy.applyResource,
          ),
        ),
      ),
    );
    await panel.settle();
    return _Amount(panel, workspace);
  }

  final PanelDriver panel;
  final RealmEditing workspace;

  FieldDriver get field => panel.field("amount formula");
  FakeRealm get realm => panel.world.requireRealm;

  /// What the draft holds as the text of the formula.
  String? get draft => switch (workspace.document.read(_source)) {
    PortablePathValue(:final value) => value.authoredString,
    _ => null,
  };

  /// The names the draft says were left alone, by where they are in its text.
  Map<(int, int), String?>? get stated =>
      switch (workspace.document.read(_formula)) {
        PortablePathValue(:final value) => statedNames(value),
        _ => null,
      };

  /// Someone else renames what the formula reads to [name].
  Future<void> renamed(String name) async {
    realm
      ..answerDisplayFormula = _calling(name)
      ..remoteChange((_) {});
    await panel.settle();
  }
}

Future<skir.DisplayFormulaResponse> Function(skir.DisplayFormulaRequest)
_calling(String name) =>
    (_) async => _reading(name);

/// The answer that the saved formula calls what it reads [name] now.
skir.DisplayFormulaResponse _reading(String name) =>
    skir.DisplayFormulaResponse.createDisplay(
      text: "$name + 1",
      names: [
        skir.FormulaDisplayName(
          stored: skir.FormulaTextSpan(start: 0, end: 11),
          shown: skir.FormulaTextSpan(start: 0, end: name.length),
        ),
      ],
    );

void main() {
  testWidgets("a saved formula reads with the names of now, and showing it "
      "changes nothing", (tester) async {
    final amount = await _Amount.show(tester);

    expect(amount.field.value, "bounty + 1");
    expect(amount.realm.formulaDisplays.single.at, _formula);

    await amount.field.focus();
    expect(amount.field.value, "bounty + 1");
    await amount.panel.press(LogicalKeyboardKey.tab);
    expect(amount.workspace.hasPendingWork, isFalse);
    expect(amount.draft, "base_reward + 1");
  });

  testWidgets("an edit writes the text the creator reads", (tester) async {
    final amount = await _Amount.show(tester);

    await amount.field.type("bounty + 12");
    await amount.panel.settle();

    expect(amount.draft, "bounty + 12");
    expect(amount.stated, {(0, 6): "base"});
    expect(amount.field.value, "bounty + 12");
    expect(amount.realm.formulaDisplays, hasLength(1));
  });

  testWidgets("a name written again is not said to be left alone", (
    tester,
  ) async {
    final amount = await _Amount.show(tester);

    await amount.field.type("base_reward + 1");
    await amount.panel.settle();
    expect(amount.draft, "base_reward + 1");
    expect(amount.stated, isEmpty);

    await amount.field.edit("base_reward + 2");
    expect(amount.stated, isEmpty);
  });

  testWidgets("a rename shows in an open formula, but never in text being "
      "written", (tester) async {
    final amount = await _Amount.show(tester);

    await amount.renamed("prize");
    expect(amount.field.value, "prize + 1");

    await amount.field.type("prize + 2");
    await amount.renamed("loot");
    expect(amount.field.value, "prize + 2");
    expect(amount.draft, "prize + 2");
  });

  testWidgets("text written before the Realm answered stays", (tester) async {
    final amount = await _Amount.show(tester);
    final late = Completer<skir.DisplayFormulaResponse>();
    amount.realm
      ..answerDisplayFormula = ((_) => late.future)
      ..remoteChange((_) {});
    await amount.panel.settle();

    await amount.field.type("bounty + 3");
    late.complete(_reading("loot"));
    await amount.panel.settle();

    expect(amount.field.value, "bounty + 3");
  });

  testWidgets("a formula reads as stored when the Realm cannot say more", (
    tester,
  ) async {
    final amount = await _Amount.show(tester, name: null);
    amount.realm
      ..answerDisplayFormula = ((_) async => throw StateError("No answer"))
      ..remoteChange((_) {});
    await amount.panel.settle();

    expect(amount.field.value, "base_reward + 1");
    expect(tester.takeException(), isNull);
  });

  testWidgets("a formula without references is not asked about", (
    tester,
  ) async {
    final amount = await _Amount.show(
      tester,
      references: skir.DataValue.createListValue(items: const []),
    );

    expect(amount.field.value, "base_reward + 1");
    expect(amount.realm.formulaDisplays, isEmpty);
  });
}

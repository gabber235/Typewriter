import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/src/drivers/component_driver.dart";
import "package:typewriter_testkit/src/drivers/semantics.dart";

/// The query of a search: its filters and the field the words are typed in.
final class QueryBarDriver extends ComponentDriver {
  QueryBarDriver(super.tester);

  /// The field with the keyboard, since the page behind a search has fields too.
  SemanticsNode get _field {
    final fields = find.semantics
        .byPredicate(
          (node) => node.getSemanticsData().flagsCollection.isTextField,
        )
        .evaluate();
    return fields.firstWhereOrNull((field) => field.isFocused) ??
        fields.lastOrNull ??
        (throw TestFailure("No search field is shown"));
  }

  /// The text in the field.
  String get text => _field.getSemanticsData().value;

  /// The filters before the text, such as `Type: Page` or `Only new`, left to
  /// right.
  List<String> get filters => [
    for (final node
        in find.semantics
            .byPredicate((node) => _filter.hasMatch(node.spoken))
            .evaluate())
      _filter.firstMatch(node.spoken)!.group(1)!,
  ];

  static final _filter = RegExp(r"^Remove (.+: .+|Only new)$");

  /// Takes the filter that reads [filter] out with a click.
  Future<void> removeFilter(String filter) async {
    final node = semanticsLabeled("Remove $filter").single;
    await tester.tapAt(node.screenRect.center);
    await settle();
  }

  /// The selected stretch of the text, or the cursor when collapsed.
  TextSelection? get selection => _field.getSemanticsData().textSelection;

  /// Where the field is on screen.
  Rect get rect => _field.screenRect;

  /// Whether the field holds the keyboard focus.
  bool get isFocused => _field.isFocused;

  /// Clicks into the field.
  Future<void> focus() async {
    await tester.tapAt(_field.screenRect.center);
    await tester.pump(kDoubleTapTimeout);
    await tester.pump();
  }

  /// Replaces the text in the field with [query], the way typing does, with
  /// the cursor at [cursor] or at the end, and lets the search react without
  /// waiting for slower completions.
  Future<void> type(String query, {int? cursor}) async {
    if (!isFocused) await focus();
    tester.testTextInput.updateEditingValue(
      TextEditingValue(
        text: query,
        selection: TextSelection.collapsed(offset: cursor ?? query.length),
      ),
    );
    await tester.pump();
  }

  /// Presses the keyboard's done action, the way Enter submits a field.
  Future<void> submit() async {
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
  }
}

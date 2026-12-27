import "dart:io";

import "package:flutter_test/flutter_test.dart";
import "package:typewriter_testkit/architecture.dart";

/// More than this and a caller can no longer see what matters. Group what
/// belongs together into an object, or let the caller pass a widget.
const _limit = 12;

/// Holds values that each stand on their own, so there is nothing to group.
const _records = {"TypewriterColors": 60, "TypewriterColors.copyWith": 60};

/// Took too many before there was a limit. Compose them when you work on them;
/// never raise a number here.
const _tooMany = {
  "PortablePresentationScope._value": 35,
  "PortablePresentationScope": 34,
  "ColorPickerField": 28,
  "ColorPickerField.mixed": 27,
  "DateTimePickerField": 26,
  "DateTimePickerField.mixed": 25,
  "Slider": 23,
  "DragHandle": 22,
  "ButtonPaint": 20,
  "Button": 19,
  "ValidatedTextField": 18,
  "EditorTextField": 18,
  "GridSelectableCard": 18,
  "TimelineStyle": 18,
  "_DropdownField": 17,
  "_SliderPainter": 16,
  "Button.icon": 16,
  "AuthoredResourceCommands": 16,
  "_QueryBarController": 16,
  "Dropdown": 15,
  "WorkEntryState": 15,
  "AuthoredResourceEditor": 15,
  "AuthoredPresentationHost": 15,
  "_CollectionHeaderFocus.collectionWithFocus": 15,
  "ColorPickerSurface": 14,
  "QueryBar": 14,
  "ManagedFocusHighlight": 13,
  "AnimatedTable": 13,
  "PortablePresentationDocument": 13,
  "PortablePresentationDocument._value": 13,
  "PortableSearchEnvironment": 13,
  "RefNatsExtension.watchProjection": 13,
  "ProjectionWatcher": 13,
  "SearchBody": 13,
};

void main() {
  test("no function takes more than $_limit parameters", () {
    final counts = parameterCountsIn(Directory("lib"));
    final large = {
      for (final found in counts)
        if (found.count > _limit) found.name: found,
    };
    final known = {..._records, ..._tooMany};
    expect(
      [
        for (final MapEntry(key: name, value: found) in large.entries)
          if (found.count > (known[name] ?? 0)) "$found",
      ],
      isEmpty,
      reason: "Compose these from parts instead.",
    );
    expect(
      [
        for (final MapEntry(key: name, value: count) in known.entries)
          if ((large[name]?.count ?? 0) < count)
            "$name takes ${large[name]?.count ?? "at most $_limit"}, not $count",
      ],
      isEmpty,
      reason: "These became smaller. Lower or remove their number.",
    );
  });

  test("the count sees constructors, methods and functions but no key", () {
    final counts = parameterCountsOf("""
class Card {
  const Card({required this.a, this.b, super.key});
  Card.small(int a);
  void move(int x, {int? y}) {}
}
extension Moves on Card {
  void turn(int by) {}
}
void show(int a, [int? b, int? c]) {}
""", file: "card.dart");
    expect(
      {for (final found in counts) found.name: found.count},
      {"Card": 2, "Card.small": 1, "Card.move": 2, "Moves.turn": 1, "show": 3},
    );
  });
}

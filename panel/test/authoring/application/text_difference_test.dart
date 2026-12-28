import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";

String _show(String before, String after) => textDifference(before, after)
    .map(
      (it) => switch (it.change) {
        TextChange.kept => it.text,
        TextChange.removed => "[-${it.text}-]",
        TextChange.added => "[+${it.text}+]",
        TextChange.skipped => "…",
      },
    )
    .join();

void main() {
  for (final (name, before, after, shown) in [
    (
      "one word",
      "The boat leaves at dawn.",
      "The boat leaves at dusk.",
      "The boat leaves at [-dawn-][+dusk+].",
    ),
    (
      "words that were added",
      "Follow me to the harbour",
      "Follow me quietly to the harbour",
      "Follow me [+quietly +]to the harbour",
    ),
    (
      "a phrase as one mark",
      "Meet me at the old mill tonight, traveller",
      "Meet me at the stone bridge tonight, traveller",
      "Meet me at the [-old mill-][+stone bridge+] tonight, traveller",
    ),
    (
      "texts that share nothing",
      "The first evening",
      "Arrival",
      "[-The first evening-][+Arrival+]",
    ),
    (
      "a sentence that was put behind it",
      "Keep your voice down.",
      "Keep your voice down. The walls listen here.",
      "Keep your voice down.[+ The walls listen here.+]",
    ),
    (
      "half a text that was written again as two texts",
      "The bell rings at six. After that nobody may leave the square.",
      "The bell rings at six. Run home when you hear it, and hide.",
      "[-The bell rings at six. After that nobody may leave the square.-][+The "
          "bell rings at six. Run home when you hear it, and hide.+]",
    ),
    (
      "a phrase that shares a small word by chance as one mark",
      "Everybody in the village knows that the old mill by the river is "
          "haunted at night",
      "Everybody in the village knows that my house near the harbour is "
          "haunted at night",
      "Everybody in the village knows that [-the old mill by the "
          "river-][+my house near the harbour+] is haunted at night",
    ),
    ("a text that was empty", "", "Hello", "[+Hello+]"),
    ("the same text", "Hello", "Hello", "Hello"),
  ]) {
    test("marks $name", () => expect(_show(before, after), shown));
  }

  test("a long text shows the words around its change", () {
    final long = List.filled(60, "waves roll in").join(" ");
    final shown = _show("$long dawn $long", "$long dusk $long");

    expect(shown, contains("[-dawn-][+dusk+]"));
    expect(shown, startsWith("…"));
    expect(shown, endsWith("…"));
    expect(shown.length, lessThan(160));
  });

  test("a very long rewritten text is still compared at once", () {
    final before = List.generate(20000, (it) => "old$it").join(" ");
    final after = List.generate(20000, (it) => "new$it").join(" ");
    final time = Stopwatch()..start();

    expect(textDifference(before, after), hasLength(2));
    expect(time.elapsed, lessThan(const Duration(seconds: 2)));
  });
}

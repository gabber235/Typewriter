import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";

void main() {
  /// Takes a word of the source by its place.
  String at(RememberedReads<List<String>> reads, int place) =>
      reads.note(place, () => reads.now[place]);

  test("follows a source that answers what was read the same", () {
    final reads = RememberedReads(["sea", "calm"]);
    at(reads, 0);

    final next = ["sea", "storm"];
    expect(reads.follow(next), isTrue);
    expect(reads.now, same(next));
    expect(at(reads, 1), "storm");
  });

  test("keeps the source it was read from when an answer is another", () {
    final first = ["sea", "calm"];
    final reads = RememberedReads(first);
    at(reads, 0);

    expect(reads.follow(["land", "calm"]), isFalse);
    expect(reads.now, same(first));
    expect(at(reads, 0), "sea");
  });

  test("compares what is in an answer", () {
    final reads = RememberedReads(["sea"]);
    reads.note(#words, () => [for (final word in reads.now) word]);

    expect(reads.follow(["sea"]), isTrue);
    expect(reads.follow(["sea", "calm"]), isFalse);
  });

  test("an answer that failed has to be read again", () {
    final reads = RememberedReads(<String>[]);
    expect(() => at(reads, 0), throwsRangeError);

    expect(reads.follow(<String>[]), isFalse);
  });

  test("an answer that fails now has to be read again", () {
    final reads = RememberedReads(["sea"]);
    at(reads, 0);

    expect(reads.follow(<String>[]), isFalse);
  });

  test("what an answer is worked out from does not count", () {
    final reads = RememberedReads(["sea", "calm"]);
    final length = reads.note(
      #length,
      () => readAsOne(() => at(reads, 0).length),
    );
    expect(length, 3);

    expect(reads.follow(["bay", "calm"]), isTrue);
  });

  test("what an inner reader reads counts for the outer one too", () {
    final outer = RememberedReads(["sea", "calm"]);
    String through(int place) => at(outer, place);
    final inner = RememberedReads(through);
    inner.note(0, () => inner.now(0));

    expect(outer.follow(["sea", "storm"]), isTrue);
    expect(outer.follow(["land", "storm"]), isFalse);
  });
}

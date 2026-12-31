import "package:flutter_test/flutter_test.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  final all = [for (var number = 0; number < 100; number++) number];

  test("a full run takes every case", () {
    expect(Cases.full.of(all, short: 5), all);
  });

  test("a short run spreads its cases from the first to the last", () {
    expect(Cases.short.of(all, short: 5), [0, 24, 49, 74, 99]);
    expect(Cases.short.of([1, 2, 3], short: 5), [1, 2, 3]);
  });

  test("an unknown name fails instead of running the short form", () {
    expect(Cases.parse("full"), Cases.full);
    expect(() => Cases.parse("everything"), throwsArgumentError);
  });
}

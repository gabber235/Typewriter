import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";

void main() {
  group("ListX", () {
    group("randomElement", () {
      test("throws exception for empty list", () {
        final list = <int>[];
        expect(list.randomElement, throwsException);
      });

      test("returns element for non-empty list", () {
        final list = [1, 2, 3];
        final result = list.randomElement();
        expect(list, contains(result));
      });

      test("returns single element for singleton list", () {
        final list = [42];
        expect(list.randomElement(), 42);
      });
    });
  });

  group("IterableX", () {
    group("minByOrNull", () {
      test("returns element with minimum value", () {
        final list = [3, 1, 4, 1, 5];
        expect(list.minByOrNull((x) => x), 1);
      });

      test("returns null for empty iterable", () {
        final list = <int>[];
        expect(list.minByOrNull((x) => x), isNull);
      });

      test("uses custom selector", () {
        final list = ["aaa", "b", "cc"];
        expect(list.minByOrNull((s) => s.length), "b");
      });
    });

    group("maxByOrNull", () {
      test("returns element with maximum value", () {
        final list = [3, 1, 4, 1, 5];
        expect(list.maxByOrNull((x) => x), 5);
      });

      test("returns null for empty iterable", () {
        final list = <int>[];
        expect(list.maxByOrNull((x) => x), isNull);
      });

      test("uses custom selector", () {
        final list = ["aaa", "b", "cc"];
        expect(list.maxByOrNull((s) => s.length), "aaa");
      });
    });
  });

  group("EntryMapIterable", () {
    test("toMap converts MapEntry iterable to map", () {
      final entries = [const MapEntry("a", 1), const MapEntry("b", 2)];
      expect(entries.toMap(), {"a": 1, "b": 2});
    });

    test("toMap handles empty iterable", () {
      final entries = <MapEntry<String, int>>[];
      expect(entries.toMap(), isEmpty);
    });
  });
}

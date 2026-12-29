import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";

void main() {
  group("StringX", () {
    group("titleCase", () {
      test("converts normal string to title case", () {
        expect("hello world".titleCase(), "Hello World");
      });

      test("returns empty string unchanged", () {
        expect("".titleCase(), "");
      });

      test("handles single word", () {
        expect("hello".titleCase(), "Hello");
      });

      test("handles already title case", () {
        expect("Hello World".titleCase(), "Hello World");
      });
    });

    test("inSentence writes a kind as a part of a sentence", () {
      expect("Element".inSentence, "element");
      expect("Event Entry".inSentence, "event entry");
      expect("NPC Talk".inSentence, "NPC talk");
      expect("Élan".inSentence, "élan");
      expect("page".inSentence, "page");
    });

    test("shortened cuts the middle and keeps the last word", () {
      String cut(String name, int most) =>
          name.shortened((shown) => shown.length <= most);
      expect(cut("Fishmonger", 10), "Fishmonger");
      expect(cut("Harbour master morning", 16), "Harbour… morning");
      expect(cut("Harbour master morning", 12), "Har… morning");
      expect(cut("Harbour master morning", 9), "Harb…ning");
      expect(cut("Unbreakable", 6), "Unb…le");
      expect(cut("Ab", 1), "Ab");
    });

    group("snakeCase", () {
      test("converts camelCase to snake_case", () {
        expect("helloWorld".snakeCase(), "hello_world");
      });

      test("converts PascalCase to snake_case", () {
        expect("HelloWorld".snakeCase(), "hello_world");
      });

      test("returns empty string unchanged", () {
        expect("".snakeCase(), "");
      });

      test("handles already snake_case", () {
        expect("hello_world".snakeCase(), "hello_world");
      });
    });

    group("formatted", () {
      test("splits on dots, title cases, and joins with pipe", () {
        expect("hello.world".formatted, "Hello | World");
      });

      test("returns empty string unchanged", () {
        expect("".formatted, "");
      });

      test("handles single segment", () {
        expect("hello".formatted, "Hello");
      });

      test("handles multiple segments", () {
        expect("one.two.three".formatted, "One | Two | Three");
      });
    });

    group("readable", () {
      for (final (written, read) in [
        ("harbour_master_morning", "Harbour master morning"),
        ("welcome", "Welcome"),
        ("quest.first_talk", "Quest | First talk"),
        ("Arrival at the quay", "Arrival at the quay"),
        ("survival-1", "survival-1"),
        ("Harbour_master", "Harbour_master"),
        ("", ""),
      ]) {
        test("reads '$written' as '$read'", () {
          expect(written.readable, read);
        });
      }
    });

    group("nullIfEmpty", () {
      test("returns null for empty string", () {
        expect("".nullIfEmpty, isNull);
      });

      test("returns string for non-empty", () {
        expect("hello".nullIfEmpty, "hello");
      });

      test("returns whitespace string unchanged", () {
        expect(" ".nullIfEmpty, " ");
      });
    });
  });
}

import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  Future<CompiledInheritanceSection> show(
    WidgetTester tester, {
    required List<Tag> tags,
    required List<skir.ResourceId> roots,
    bool book = true,
    double width = 400,
    TextDirection direction = TextDirection.ltr,
  }) async {
    await tester.showComponent(
      Directionality(
        textDirection: direction,
        child: SizedBox(
          width: width,
          child: CompiledTagInheritanceInspector(
            document: compiledTagInheritanceDocument(tags: tags, roots: roots),
            resource: book
                ? compiledInheritanceBookId
                : compiledInheritanceTagId,
          ),
        ),
      ),
    );
    return CompiledInheritanceSection(book: book);
  }

  for (final book in [true, false]) {
    final subject = book ? "Book" : "Tag";
    testWidgets("compiled $subject hides an empty inheritance section", (
      tester,
    ) async {
      final section = await show(
        tester,
        tags: const [],
        roots: const [],
        book: book,
      );

      expect(section.finder, findsNothing);
      expect(find.text(book ? "Tags" : "Parents"), findsOneWidget);
    });

    testWidgets("compiled $subject names a tag that applies", (tester) async {
      final section = await show(
        tester,
        tags: [tag("Quest")],
        roots: [tag("Quest").tagId],
        book: book,
      );

      expect(section.label("Quest"), findsOneWidget);
    });
  }

  for (final direction in TextDirection.values) {
    testWidgets("each parent stands further in than the tag it is a parent of "
        "in $direction", (tester) async {
      final section = await show(
        tester,
        tags: [
          tag("Quest", parents: [tag("Story").tagId]),
          tag("Story", parents: [tag("Content").tagId]),
          tag("Content"),
        ],
        roots: [tag("Quest").tagId],
        direction: direction,
      );

      final places = [
        for (final name in ["Quest", "Story", "Content"])
          tester.getRect(section.label(name)),
      ];
      for (final (child, parent) in [
        (places[0], places[1]),
        (places[1], places[2]),
      ]) {
        expect(parent.top, greaterThanOrEqualTo(child.bottom));
        expect(switch (direction) {
          TextDirection.ltr => parent.left - child.left,
          TextDirection.rtl => child.right - parent.right,
        }, greaterThan(8));
      }
    });
  }

  testWidgets("a parent that two tags share shows below both", (tester) async {
    final section = await show(
      tester,
      tags: [
        tag("Quest", parents: [tag("Shared").tagId]),
        tag("Region", parents: [tag("Shared").tagId]),
        tag("Shared", parents: [tag("Story").tagId, tag("Content").tagId]),
        tag("Story"),
        tag("Content"),
      ],
      roots: [tag("Quest").tagId, tag("Region").tagId],
    );

    for (final name in ["Shared", "Story", "Content"]) {
      expect(section.label(name), findsNWidgets(2), reason: name);
    }
  });

  testWidgets("a long tag name wraps in a narrow inspector", (tester) async {
    const name =
        "A long inherited quest tag whose complete name remains readable";
    final section = await show(
      tester,
      tags: [tag(name)],
      roots: [tag(name).tagId],
      width: 280,
    );

    final label = tester.getRect(section.label(name));
    expect(label.width, lessThanOrEqualTo(280));
    expect(label.height, greaterThan(30));
  });
}

import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";

/// The compiled inheritance section of a shown resource inspector: the
/// effective Tags of a Book, or the inheritance of a Tag when [book] is
/// false.
final class CompiledInheritanceSection {
  CompiledInheritanceSection({bool book = true})
    : finder = find.byKey(ValueKey(book ? "effective-tags" : "inheritance"));

  /// The section itself.
  final Finder finder;

  /// Every visible label reading [name] inside the section.
  Finder label(String name) =>
      find.descendant(of: finder, matching: find.text(name));
}

import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";

/// Rename the book, then undo and redo it from the action row.
@widgetbook.UseCase(
  name: "Undo and redo",
  type: RealmUndoShortcuts,
  path: "Library and pages/Realm",
)
Widget realmUndoShortcutsUseCase(BuildContext context) => Story([
  signedIn(ada, organization: acme),
  realm(books: [book("Atlas")]),
]);

/// Rename the book, then undo and redo it from the menu in the app bar.
@widgetbook.UseCase(
  name: "Undo and redo on a phone",
  type: RealmHistoryButton,
  path: "Library and pages/Realm",
)
Widget realmHistoryButtonUseCase(BuildContext context) => Story([
  signedIn(ada, organization: acme),
  realm(books: [book("Atlas")]),
  window(const Size(390, 844)),
]);

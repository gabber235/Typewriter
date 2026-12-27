import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";

/// The sheet that holds menus on a phone. It starts open; closing it leaves
/// the button that opens it again.
@widgetbook.UseCase(
  name: "Phone sheet",
  type: BottomSheet,
  path: "Building blocks/Menus and dialogs",
)
Widget panelSheetUseCase(BuildContext context) {
  final books = context.knobs.int.slider(
    label: "Books",
    initialValue: 4,
    min: 0,
    max: 40,
  );
  return Story(const [
    compact,
  ], at: PanelLocation.component(_SheetStage(books: books)));
}

class _SheetStage extends HookWidget {
  const _SheetStage({required this.books});

  final int books;

  @override
  Widget build(BuildContext context) {
    final chosen = useState(0);
    void open() => unawaited(
      showPanelSheet<void>(
        context: context,
        builder: (context) => ChoiceMenu(
          searchHint: "Search books",
          emptyMessage: "No books yet",
          sections: [
            ChoiceMenuSection(
              entries: [
                for (var book = 0; book < books; book++)
                  ChoiceMenuEntry(
                    label: "Book ${book + 1}",
                    icon: const Icon(Icons.menu_book),
                    checked: book == chosen.value,
                    onSelected: () {
                      chosen.value = book;
                      Navigator.of(context).pop();
                    },
                  ),
              ],
            ),
          ],
        ),
      ),
    );
    useEffect(() {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) open();
      });
      return null;
    }, const []);
    return Button(
      label: "Choose a book",
      strength: ButtonStrength.solid,
      onPressed: open,
    );
  }
}

import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// Everything a formula can start with where it stands, to look through and to
/// write with a click.
class FormulaNames extends HookWidget {
  const FormulaNames({
    required this.session,
    required this.onWritten,
    super.key,
  });

  final FormulaSession session;

  /// Called after a click wrote one.
  final VoidCallback onWritten;

  @override
  Widget build(BuildContext context) {
    useListenable(session);
    final query = useTextEditingController();
    final typed = useValueListenable(query).text.trim();
    final shown = [
      for (final name in session.names)
        if (name.label.toLowerCase().contains(typed.toLowerCase())) name,
    ];
    void write(skir.FormulaCompletion name) {
      final selection = session.text.selection;
      final at = TextRange(start: selection.start, end: selection.end);
      final entry = FormulaSuggestion.of(
        name,
        after: at.textAfter(session.text.text),
      );
      session.replace(at, entry.insert, caret: entry.caret);
      onWritten();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: context.spacing.space2,
      children: [
        EditorTextField(
          controller: query,
          semanticLabel: "Find something to use",
          look: const FieldLook(
            hint: "Find something to use",
            leading: Icon(Icons.search_rounded),
          ),
        ),
        Expanded(
          child: shown.isEmpty
              ? Padding(
                  padding: EdgeInsets.all(context.spacing.space3),
                  child: Text(
                    typed.isEmpty
                        ? "What a formula here can read shows up in this list."
                        : "Nothing here is called $typed.",
                    style: helperTextStyleOf(context).resolve({}),
                  ),
                )
              : Material(
                  type: MaterialType.transparency,
                  child: ListView.builder(
                    padding: EdgeInsets.zero,
                    itemCount: shown.length,
                    itemBuilder: (context, index) {
                      final entry = FormulaSuggestion.of(
                        shown[index],
                        after: "",
                      );
                      return Pressable(
                        label: entry.type == null
                            ? entry.label
                            : "${entry.label}, ${entry.type}",
                        tooltip: entry.about,
                        onPressed: session.canWrite
                            ? () => write(shown[index])
                            : null,
                        child: FormulaEntry(entry, typed: typed),
                      );
                    },
                  ),
                ),
        ),
      ],
    );
  }
}

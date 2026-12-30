import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/data/authoring/harbour_formulas.dart";
import "package:widgetbook_workspace/support/press.dart";
import "package:widgetbook_workspace/support/story.dart";

/// The formula of a field, with a Realm that knows the harbour town and
/// follows Ada. Type a name, rest the mouse on a part or open the large editor.
@widgetbook.UseCase(
  name: "Writing a formula",
  type: FormulaField,
  path: "Inspector/Fields",
)
Widget formulaFieldUseCase(BuildContext context) {
  final shown = context.knobs.object.dropdown(
    label: "Formula",
    options: _Shown.values,
    labelBuilder: (shown) => shown.label,
  );
  return Story(
    const [],
    presses: shown.presses,
    at: PanelLocation.component(
      SizedBox(
        width: 400,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 360),
          child: _Written(key: ValueKey(shown), shown: shown),
        ),
      ),
    ),
  );
}

/// The large editor over the field it belongs to. Close it and the caret is
/// where it was.
@widgetbook.UseCase(
  name: "Large formula editor",
  type: FormulaWorkshop,
  path: "Inspector/Fields",
)
Widget formulaWorkshopUseCase(BuildContext context) {
  final searching = context.knobs.boolean(label: "Searching");
  return Story(
    const [],
    presses: [
      Press.on("Write in a larger editor"),
      if (searching) ...[Press.on("Find"), Press.typing("base")],
    ],
    at: PanelLocation.component(
      const SizedBox(width: 400, child: _Written(shown: _Shown.long)),
    ),
  );
}

enum _Shown {
  short("Short", "Reward", "Int", "keeper_reward * 2"),
  template("Text with values", "Message", "String", HarbourFormulas.template),
  long("Long", "Reward", "Int", HarbourFormulas.long),
  mistake("With a misspelled name", "Reward", "Int", HarbourFormulas.mistake),
  saved("Reads what is saved", "Reward", "Int", HarbourFormulas.saved),
  suggesting("While typing a name", "Reward", "Int", "keeper_reward * 2"),
  calling("While writing a call", "Reward", "Int", "max(coins, )"),
  explained("Mouse on a name", "Reward", "Int", "keeper_reward * 2"),
  empty("Nothing yet", "Reward", "Int", "");

  const _Shown(this.label, this.title, this.wanted, this.source);

  final String label;
  final String title;
  final String wanted;
  final String source;

  List<Press> get presses => switch (this) {
    short || template || long || empty => const [],
    mistake || saved => [Press.first<EditableText>()],
    suggesting => [
      Press.first<EditableText>(),
      Press.typing("keeper_reward + m"),
    ],
    calling => [Press.first<EditableText>(), Press.typing("max(coins, ")],
    explained => [Press.resting<EditableText>(from: 40)],
  };
}

class _Written extends HookWidget {
  const _Written({required this.shown, super.key});

  final _Shown shown;

  @override
  Widget build(BuildContext context) {
    final source = useState(shown.source);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: context.spacing.space2,
      children: [
        Text(shown.title, style: Theme.of(context).textTheme.labelLarge),
        FormulaField(
          source: source.value,
          title: shown.title,
          semanticLabel: "${shown.title} formula",
          wanted: shown.wanted,
          help: const HarbourFormulas().help,
          onChanged: (text) => source.value = text,
        ),
      ],
    );
  }
}

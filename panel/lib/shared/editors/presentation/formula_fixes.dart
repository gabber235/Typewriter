import "package:typewriter_panel/typewriter_panel.dart";

/// A button for each way to take away what is wrong with a formula that reads
/// [source], with what it changes. It shows nothing until there is one, and asks
/// again for every [explanation] of the formula: what the rest of its chain
/// gives can have changed.
class FormulaFixes extends HookWidget {
  const FormulaFixes({
    required this.source,
    required this.explanation,
    required this.fix,
    required this.onFixed,
    super.key,
  });

  final String source;
  final int explanation;
  final FormulaFixer fix;
  final VoidCallback onFixed;

  @override
  Widget build(BuildContext context) {
    final asked = useState(0);
    final answer = useFuture(
      useMemoized(() => fix(source), [source, explanation, asked.value]),
      preserveState: false,
    );
    if (answer.hasError) {
      return Row(
        children: [
          Expanded(
            child: Text(
              "What can fix this could not be found.",
              style: context.theme.textTheme.bodySmall,
            ),
          ),
          TextButton(
            onPressed: () => asked.value++,
            child: const Text("Retry"),
          ),
        ],
      );
    }
    final fixes = answer.data;
    if (fixes == null || fixes.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: EdgeInsets.only(top: context.spacing.space1),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: context.spacing.space1,
        children: [
          for (final fix in fixes)
            FormulaFixButton(
              label: fix.label,
              detail: fix.detail,
              onPressed: () => fix.apply() ? onFixed() : asked.value++,
            ),
        ],
      ),
    );
  }
}

/// One change to a formula that its creator can choose, with why below it.
class FormulaFixButton extends StatelessWidget {
  const FormulaFixButton({
    required this.label,
    required this.detail,
    required this.onPressed,
    super.key,
  });

  final String label;
  final String detail;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: context.spacing.space1,
    children: [
      OutlinedButton.icon(
        onPressed: onPressed,
        icon: const Icon(Icons.auto_fix_high),
        label: Align(
          alignment: AlignmentDirectional.centerStart,
          child: Text(label),
        ),
      ),
      Text(detail, style: context.theme.textTheme.bodySmall),
    ],
  );
}

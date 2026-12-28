import "package:typewriter_panel/typewriter_panel.dart";

/// A button for each way to take away what is wrong with a formula that reads
/// [source], with what it changes. It shows nothing until there is one.
class FormulaFixes extends HookWidget {
  const FormulaFixes({
    required this.source,
    required this.fix,
    required this.onFixed,
    super.key,
  });

  final String source;
  final FormulaFixer fix;
  final VoidCallback onFixed;

  @override
  Widget build(BuildContext context) {
    final asked = useState(0);
    final fixes = useFuture(
      useMemoized(() => fix(source), [source, asked.value]),
      preserveState: false,
    ).data;
    if (fixes == null || fixes.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: EdgeInsets.only(top: context.spacing.space1),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: context.spacing.space1,
        children: [
          for (final fix in fixes) ...[
            OutlinedButton.icon(
              onPressed: () => fix.apply() ? onFixed() : asked.value++,
              icon: const Icon(Icons.auto_fix_high),
              label: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(fix.label),
              ),
            ),
            Text(fix.detail, style: context.theme.textTheme.bodySmall),
          ],
        ],
      ),
    );
  }
}

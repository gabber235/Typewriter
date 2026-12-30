import "package:typewriter_panel/typewriter_panel.dart";

/// A button for each change elsewhere that takes away what is wrong with the
/// formula of [session], with what it changes. It shows nothing until there is
/// one, and asks again for every answer about the formula: what the rest of its
/// chain gives can have changed.
class FormulaFixes extends HookWidget {
  const FormulaFixes({required this.session, required this.onFixed, super.key});

  final FormulaSession session;
  final VoidCallback onFixed;

  @override
  Widget build(BuildContext context) {
    useListenable(session);
    final fix = session.canWrite ? session.help.fix : null;
    return ChangingSize(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topLeft,
      child: switch ((fix, session.fixable)) {
        (final fix?, final answer?) => _Fixes(
          source: session.text.text,
          answer: answer,
          fix: fix,
          onFixed: () {
            session.refresh();
            onFixed();
          },
        ),
        _ => const SizedBox(width: double.infinity),
      },
    );
  }
}

class _Fixes extends HookWidget {
  const _Fixes({
    required this.source,
    required this.answer,
    required this.fix,
    required this.onFixed,
  });

  final String source;

  /// Which answer about the formula the fixes are for.
  final int answer;
  final FormulaFixer fix;
  final VoidCallback onFixed;

  @override
  Widget build(BuildContext context) {
    final asked = useState(0);
    final found = useFuture(
      useMemoized(() => fix(source), [source, answer, asked.value]),
      preserveState: false,
    );
    final quiet = helperTextStyleOf(context).resolve({});
    final List<Widget> rows;
    if (found.hasError) {
      rows = [
        Text("Nobody could look for a way to fix this.", style: quiet),
        Button(
          label: "Try again",
          size: ButtonSize.small,
          icon: const Icon(Icons.refresh_rounded),
          onPressed: () => asked.value++,
        ),
      ];
    } else {
      rows = [
        for (final fix in found.data ?? const <FormulaFix>[])
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: context.spacing.space1,
            children: [
              Button(
                label: fix.label,
                size: ButtonSize.small,
                icon: const Icon(Icons.auto_fix_high_rounded),
                onPressed: () => fix.apply() ? onFixed() : asked.value++,
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: FormulaWords(fix.detail, style: quiet, maxLines: 4),
              ),
            ],
          ),
      ];
    }
    if (rows.isEmpty) return const SizedBox(width: double.infinity);
    return Padding(
      padding: EdgeInsets.only(top: context.spacing.space1),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: context.spacing.space2,
        children: rows,
      ),
    );
  }
}

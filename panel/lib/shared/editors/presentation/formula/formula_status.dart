import "package:typewriter_panel/typewriter_panel.dart";

/// The line below a formula: what is wrong with it and how to fix that, or else
/// what a person may not expect of it, or else what it gives.
///
/// It is always there, so nothing below it moves when a person starts to write
/// or makes a mistake.
class FormulaStatus extends HookWidget {
  const FormulaStatus({
    required this.session,
    this.wanted,
    this.findings = const [],
    super.key,
  });

  final FormulaSession session;

  /// The type the formula must give, or null when any will do.
  final String? wanted;

  /// What the Realm found wrong when the formula was saved last.
  final List<String> findings;

  @override
  Widget build(BuildContext context) {
    useListenable(session);
    final advice = session.advice.firstOrNull;
    final more = session.advice.length - 1;
    final still = MediaQuery.disableAnimationsOf(context);
    final finding = advice == null && session.text.text == session.saved
        ? findings.firstOrNull
        : null;
    final Widget line;
    if (advice != null || finding != null) {
      line = _Problem(
        key: ValueKey(advice?.message ?? finding),
        message: advice?.message ?? finding!,
        more: advice == null ? 0 : more,
        fix: session.canWrite ? advice?.fix : null,
        onFix: session.take,
      );
    } else if (session.notes.isNotEmpty) {
      line = _Notes(
        session.notes,
        key: ValueKey(session.notes.map((it) => it.message).join()),
        onFix: session.canWrite ? session.take : null,
      );
    } else {
      final empty = session.text.text.trim().isEmpty;
      final type = empty ? wanted : session.gives ?? wanted;
      line = type == null
          ? const SizedBox(width: double.infinity)
          : _Says(switch (session.grammar) {
              FormulaGrammar.changes => "Changes stored values when it runs",
              _ => "${empty ? "Must give" : "Gives"} `$type`",
            }, key: ValueKey(empty));
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 6, 2, 0),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 20),
        child: ChangingSize(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topLeft,
          child: AnimatedSwitcher(
            duration: still ? Duration.zero : const Duration(milliseconds: 160),
            layoutBuilder: (current, previous) => Stack(
              children: [
                // What leaves gives no size, so what is below moves once.
                for (final child in previous)
                  Positioned(top: 0, left: 0, right: 0, child: child),
                ?current,
              ],
            ),
            child: line,
          ),
        ),
      ),
    );
  }
}

class _Says extends StatelessWidget {
  const _Says(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: FormulaWords(
      text,
      style: helperTextStyleOf(context).resolve({}),
      maxLines: 2,
    ),
  );
}

/// What a person may not expect of the formula, each with what to write to get
/// the other thing.
class _Notes extends StatelessWidget {
  const _Notes(this.notes, {required this.onFix, super.key});

  final List<FormulaAdvice> notes;
  final ValueChanged<FormulaCorrection>? onFix;

  @override
  Widget build(BuildContext context) {
    final style = helperTextStyleOf(context).resolve({});
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: context.spacing.space1,
      children: [
        for (final (index, note) in notes.indexed) ...[
          FormulaWords(note.message, style: style, maxLines: 4),
          if ((onFix, note.fix) case (final onFix?, final fix?))
            Button(
              label: fix.does,
              size: ButtonSize.small,
              command: index == 0 ? FieldCommands.fixFormula : null,
              icon: const Icon(Icons.swap_horiz_rounded),
              onPressed: () => onFix(fix),
            ),
        ],
      ],
    );
  }
}

class _Problem extends StatelessWidget {
  const _Problem({
    required this.message,
    required this.more,
    required this.fix,
    required this.onFix,
    super.key,
  });

  final String message;
  final int more;
  final FormulaCorrection? fix;
  final ValueChanged<FormulaCorrection> onFix;

  @override
  Widget build(BuildContext context) {
    final ground = ProblemGround.of(context, severe: true);
    final said = switch (more) {
      0 => message,
      1 => "$message, and 1 more problem",
      _ => "$message, and $more more problems",
    };
    return SizedBox(
      width: double.infinity,
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: context.spacing.space2,
        runSpacing: context.spacing.space1,
        children: [
          Semantics(
            liveRegion: true,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: ground.color,
                borderRadius: BorderRadius.circular(7),
              ),
              child: Padding(
                padding: EdgeInsets.fromLTRB(3, 2, context.spacing.space2, 2),
                child: Surface(
                  color: ground.color,
                  foreground: ground.content,
                  child: ProblemLine(
                    said,
                    style: helperTextStyleOf(context)
                        .resolve({})
                        .copyWith(
                          color: ground.content,
                          fontStyle: FontStyle.normal,
                        ),
                  ),
                ),
              ),
            ),
          ),
          if (fix case final fix?)
            Button(
              label: fix.does,
              size: ButtonSize.small,
              command: FieldCommands.fixFormula,
              icon: const Icon(Icons.auto_fix_high_rounded),
              onPressed: () => onFix(fix),
            ),
        ],
      ),
    );
  }
}

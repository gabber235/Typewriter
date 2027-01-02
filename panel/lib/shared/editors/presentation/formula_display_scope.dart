import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// Lets the text input below it show [formula] with the names of now instead
/// of the stored ones. It shows the stored text until the first answer, when
/// [formula] is null and when nobody can say more.
class FormulaDisplayScope extends HookWidget {
  const FormulaDisplayScope({
    required this.formula,
    required this.child,
    super.key,
  });

  final SavedFormula? formula;
  final Widget child;

  /// What the text input at [context] shows, or null for its own value.
  static String? maybeOf(BuildContext context) => displayOf(context)?.text;

  /// What the formula at [context] reads as, or null when it reads as it is
  /// stored or nobody said more yet.
  static skir.FormulaDisplay? displayOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_ShownFormula>()?.display;

  @override
  Widget build(BuildContext context) {
    final formula = this.formula;
    final answer = useState<_Display?>(null);
    final observation = useListenableSelector(
      formula?.changes,
      formula?.observation ?? () => null,
    );
    useEffect(() {
      if (formula == null) return null;
      var current = true;
      Future<void> read() async {
        skir.FormulaDisplay? shown;
        try {
          shown = await formula.display();
        } on Object {
          // The stored text means the same, so it still can be edited.
          return;
        }
        if (!current || shown == null) return;
        answer.value = _Display(formula.at, formula.source, shown);
      }

      unawaited(read());
      return () => current = false;
    }, [formula?.at, formula?.source, observation]);
    // An answer stays while the same text is asked about again, so a save
    // elsewhere does not make the names flicker.
    final display = answer.value;
    final shows =
        formula != null &&
        display != null &&
        display.at == formula.at &&
        display.source == formula.source;
    return _ShownFormula(display: shows ? display.shown : null, child: child);
  }
}

/// What the formula [source] at [at] is [shown] as.
final class _Display {
  const _Display(this.at, this.source, this.shown);

  final skir.ValueLocation at;
  final String source;
  final skir.FormulaDisplay shown;
}

class _ShownFormula extends InheritedWidget {
  const _ShownFormula({required this.display, required super.child});

  final skir.FormulaDisplay? display;

  @override
  bool updateShouldNotify(_ShownFormula oldWidget) =>
      oldWidget.display != display;
}

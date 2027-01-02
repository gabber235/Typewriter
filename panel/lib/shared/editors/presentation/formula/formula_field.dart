import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// The field of a formula in the inspector. It is a line high for a short one,
/// grows with what is written, and opens into a [FormulaWorkshop] with the
/// same caret, selection and history.
class FormulaField extends HookWidget {
  const FormulaField({
    required this.source,
    required this.title,
    this.semanticLabel,
    this.onChanged,
    this.help = const FormulaHelp(),
    this.wanted,
    this.grammar = FormulaGrammar.expression,
    this.markup,
    this.findings = const [],
    this.look = const FieldLook(),
    this.states,
    this.enabled = true,
    super.key,
  });

  /// A longer formula scrolls here, so it does not push the fields after it out
  /// of reach.
  static const _mostLines = 12;

  /// The text as the document holds it.
  final String source;

  /// What the formula is for, such as "Reward".
  final String title;

  /// The name assistive technology reads for the text.
  final String? semanticLabel;

  /// Saves the text, or null while a person may only read it.
  final ValueChanged<String>? onChanged;
  final FormulaHelp help;

  /// The type the formula must give, or null when any will do.
  final String? wanted;

  /// What the whole text is read as.
  final FormulaGrammar grammar;

  /// What the tags in the texts of the formula do, when it gives such a text.
  final skir.TextMarkup? markup;

  /// What the Realm found wrong when the formula was saved last.
  final List<String> findings;
  final FieldLook look;
  final WidgetStatesController? states;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final session =
        useMemoized(
            () => FormulaSession(
              source: source,
              grammar: grammar,
              markup: markup,
            ),
            [grammar, markup],
          )
          ..help = help
          ..write = enabled ? onChanged : null;
    final workshop = useRef<_OpenWorkshop?>(null);
    useEffect(
      () => () {
        final open = workshop.value;
        if (open == null) return session.dispose();
        // The formula is gone while a person looks at it, such as when someone
        // else removed it.
        session.write = null;
        unawaited(open.closed.whenComplete(session.dispose));
        WidgetsBinding.instance.addPostFrameCallback((_) => open.close());
      },
      [session],
    );
    useEffect(() {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => session.observe(source),
      );
      return null;
    }, [source]);
    final field = useInputFieldController(
      inputDebugLabel: "Formula",
      surroundingDebugLabel: "Surrounding formula",
    );

    Future<void> open() async {
      if (workshop.value != null) return;
      final typed = field.inputFocusNode.hasFocus;
      final route = _OpenWorkshop();
      workshop.value = route;
      route.closed = showAdvancedDialog<void>(
        context: context,
        builder: (context) {
          route.context = context;
          return FormulaWorkshop(
            session: session,
            title: title,
            wanted: wanted,
            findings: findings,
          );
        },
      );
      await route.closed;
      workshop.value = null;
      if (!context.mounted) return;
      typed ? field.requestInputFocus() : field.requestSurroundingFocus();
    }

    final opens = ActionShortcut(
      command: FieldCommands.openFormula,
      priority: 90,
      onInvoke: (_) => open(),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _FadesBelow(
          focus: field.inputFocusNode,
          child: FormulaEditorField(
            session: session,
            field: field,
            semanticLabel: semanticLabel ?? title,
            states: states,
            enabled: enabled,
            onFinish: field.requestSurroundingFocus,
            mostLines: _mostLines,
            always: [opens],
            look: look.copyWith(
              hint: look.hint ?? "Write a formula",
              trailing: [
                ...look.trailing,
                Button.icon(
                  label: "Write in a larger editor",
                  command: FieldCommands.openFormula,
                  size: ButtonSize.small,
                  icon: const Icon(Icons.open_in_full_rounded),
                  onPressed: open,
                ),
              ],
            ),
          ),
        ),
        FormulaStatus(session: session, wanted: wanted, findings: findings),
        FormulaFixes(session: session, onFixed: field.requestInputFocus),
      ],
    );
  }
}

/// Fades the last line of [child] while there are more below it.
class _FadesBelow extends HookWidget {
  const _FadesBelow({required this.focus, required this.child});

  final FocusNode focus;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final more = useState(false);
    useListenable(focus);
    bool measured(ScrollMetrics metrics) {
      final now = metrics.axis == Axis.vertical && metrics.extentAfter > 4;
      if (now != more.value) {
        // Measured while the text is laid out.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (context.mounted) more.value = now;
        });
      }
      return false;
    }

    final fill = WellColors.of(context).fill;
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (moved) => measured(moved.metrics),
      child: NotificationListener<ScrollUpdateNotification>(
        onNotification: (moved) => measured(moved.metrics),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            child,
            Positioned(
              left: 2,
              right: 48,
              bottom: 2,
              height: 36,
              child: IgnorePointer(
                child: AnimatedOpacity(
                  opacity: more.value && !focus.hasFocus ? 1 : 0,
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 160),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: const BorderRadius.only(
                        bottomLeft: Radius.circular(Well.radius),
                      ),
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [fill.withValues(alpha: 0), fill],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The large editor while it is open over a field.
final class _OpenWorkshop {
  late Future<void> closed;
  BuildContext? context;

  void close() {
    final context = this.context;
    if (context != null && context.mounted) Navigator.of(context).pop();
  }
}

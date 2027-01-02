import "package:typewriter_panel/typewriter_panel.dart";

/// A [name] with a mark beside it that tells what it is for. The words come on
/// a card while a person points at either of them, so they take no room from
/// what someone who knows them works on.
///
/// Put it in an [ExplainsByKey] to have the keyboard show the same card.
class Explained extends StatelessWidget {
  const Explained({required this.about, this.name, super.key});

  /// What the card says.
  final String about;

  /// Null shows the mark alone, for something that is named elsewhere.
  final Widget? name;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: about,
    state: ExplainsByKey._cardOf(context),
    trigger: TooltipTriggerMode.tap,
    // What it explains already says it as its hint.
    excludeFromSemantics: true,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (name case final name?) Flexible(child: name),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          child: ExcludeSemantics(
            child: Icon(
              Icons.info_outline_rounded,
              size: 15,
              color: context.colors.contentHelper,
            ),
          ),
        ),
      ],
    ),
  );
}

/// Shows the card of the [Explained] in [child] with a key, while the keyboard
/// is anywhere in it. Nothing happens while [child] explains nothing.
class ExplainsByKey extends HookWidget {
  const ExplainsByKey({required this.explains, required this.child, super.key});

  /// Whether there is something to tell.
  final bool explains;
  final Widget child;

  static GlobalKey<RawTooltipState>? _cardOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_ExplainedCard>()?.card;

  @override
  Widget build(BuildContext context) {
    final card = useMemoized(GlobalKey<RawTooltipState>.new);
    return RegisteredActionShortcuts(
      shortcuts: [
        if (explains)
          ActionShortcut(
            command: FieldCommands.explainField,
            priority: 70,
            onInvoke: (_) => card.currentState?.ensureTooltipVisible(),
          ),
      ],
      child: _ExplainedCard(card: explains ? card : null, child: child),
    );
  }
}

class _ExplainedCard extends InheritedWidget {
  const _ExplainedCard({required this.card, required super.child});

  final GlobalKey<RawTooltipState>? card;

  @override
  bool updateShouldNotify(_ExplainedCard old) => card != old.card;
}

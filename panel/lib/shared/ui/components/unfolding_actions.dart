import "package:typewriter_panel/typewriter_panel.dart";

/// One thing that [UnfoldingActions] offers.
@immutable
class UnfoldingAction {
  const UnfoldingAction({
    required this.label,
    required this.icon,
    required this.onPressed,
    this.reason,
    this.color,
    this.hold,
  });

  final String label;
  final Widget icon;
  final Color? color;
  final ButtonHold? hold;

  /// Why it cannot be done now.
  final String? reason;

  /// Gets the context of what unfolds, which stays when this is gone.
  final void Function(BuildContext context)? onPressed;
}

/// A small button that unfolds into every one of [actions] above it, once a
/// person points at it or presses it. A single action has nothing to unfold, so
/// it is the button itself.
class UnfoldingActions extends StatelessWidget {
  const UnfoldingActions({required this.actions, this.label, super.key});

  final List<UnfoldingAction> actions;

  /// What they are for, such as the name of a field.
  final String? label;

  @override
  Widget build(BuildContext context) {
    if (actions.isEmpty) return const SizedBox.shrink();
    if (actions.singleOrNull case final only?) {
      return Button.icon(
        label: only.label,
        tooltip: only.reason,
        icon: only.icon,
        size: ButtonSize.small,
        color: only.color ?? context.colors.contentSecondary,
        hold: only.hold,
        onPressed: switch (only.onPressed) {
          final press? => () => press(context),
          null => null,
        },
      );
    }
    final reasons = {for (final action in actions) ?action.reason};
    // What holds for all of them is said once.
    final shared =
        reasons.length == 1 && actions.every((action) => action.reason != null)
        ? reasons.single
        : null;
    return AnchoredPopup(
      targetAnchor: Alignment.topRight,
      popupAnchor: Alignment.bottomRight,
      offset: const Offset(0, -2),
      builder: (context, show) => Button.icon(
        label: label == null ? "Actions" : "Actions for $label",
        tooltip: "",
        icon: const Icon(Icons.bolt_rounded),
        size: ButtonSize.small,
        color: context.colors.contentSecondary,
        onPressed: show,
      ),
      popupBuilder: (popup, close) => SingleChildScrollView(
        padding: EdgeInsets.all(context.spacing.space1),
        child: IntrinsicWidth(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (shared != null) _Reason(shared),
              for (final action in actions)
                _Unfolded(
                  action: action,
                  saysWhy: shared == null,
                  onPressed: switch (action.onPressed) {
                    final press? => () {
                      close();
                      press(context);
                    },
                    null => null,
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Unfolded extends StatelessWidget {
  const _Unfolded({
    required this.action,
    required this.saysWhy,
    required this.onPressed,
  });

  final UnfoldingAction action;

  /// Whether the reason stands below it, for when it is not said elsewhere.
  final bool saysWhy;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Button(
        label: action.label,
        tooltip: "",
        icon: action.icon,
        // It reads as a list, so the words begin below each other.
        trailing: const SizedBox.shrink(),
        strength: ButtonStrength.plain,
        color: action.color,
        hold: action.hold,
        onPressed: onPressed,
      ),
      if (action.reason case final reason? when saysWhy) _Reason(reason),
    ],
  );
}

/// Why something cannot be done now, where a person looks for it.
class _Reason extends StatelessWidget {
  const _Reason(this.reason);

  final String reason;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.symmetric(
      horizontal: context.spacing.space3,
      vertical: context.spacing.space1,
    ),
    child: Text(
      reason,
      style: context.theme.textTheme.bodySmall?.copyWith(
        color: Surface.secondaryForegroundOf(context),
      ),
    ),
  );
}

import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// Renders an operation's inspector button in its declared emphasis, with its
/// authoritative disabled reason.
class ResourceOperationButton extends StatelessWidget {
  const ResourceOperationButton({
    required this.presentation,
    this.disabledReason,
    this.hold,
    this.onInvoke,
    super.key,
  });

  final skir.OperationPresentation presentation;
  final String? disabledReason;

  /// Asks a person to hold the button before it runs.
  final ButtonHold? hold;
  final VoidCallback? onInvoke;

  @override
  Widget build(BuildContext context) {
    final onPressed = disabledReason == null ? onInvoke : null;
    final destructive = presentation.tone == skir.HeaderActionTone.destructive;
    final variant = switch (presentation.inspector) {
      skir.OperationInspector_buttonWrapper(:final value) => value,
      _ => skir.ButtonVariant.outlined,
    };
    // The destructive tone is more than a colour: the hint announces it.
    return Button(
      hint: destructive ? "Destructive" : null,
      label: presentation.label,
      tooltip: disabledReason ?? presentation.description,
      icon: presentation.icon.isEmpty ? null : Icones(presentation.icon),
      // Taking something away is never the loudest thing to do here.
      strength: switch (variant) {
        _ when destructive => ButtonStrength.plain,
        skir.ButtonVariant.filled => ButtonStrength.solid,
        skir.ButtonVariant.text => ButtonStrength.plain,
        _ => ButtonStrength.soft,
      },
      size: ButtonSize.small,
      color: destructive || hold?.weight == HoldWeight.permanent
          ? context.colors.danger
          : null,
      hold: hold,
      onPressed: onPressed,
    );
  }
}

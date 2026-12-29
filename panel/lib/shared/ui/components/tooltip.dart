import "package:typewriter_panel/typewriter_panel.dart";

/// Says [message] at [child] while a person points at it.
///
/// Below a [TooltipVisibility] that hides them there is none, for what tells it
/// all in a tip of its own.
///
/// With a [command] its keys stand beside the message, so that people learn the
/// keys from the buttons they already use.
class Tooltip extends HookConsumerWidget {
  const Tooltip({
    required this.message,
    required this.child,
    this.words,
    this.command,
    this.state,
    this.trigger = TooltipTriggerMode.longPress,
    this.excludeFromSemantics = false,
    this.look = const TooltipLook(),
    super.key,
  });

  /// What it says. Without any words there is no tooltip.
  final String message;

  /// Stands on the card instead of [message], which a screen reader still says.
  final Widget? words;
  final Command? command;

  /// Shows it from elsewhere, such as when the keyboard comes to [child].
  final GlobalKey<RawTooltipState>? state;

  /// What shows it by touch.
  final TooltipTriggerMode trigger;

  /// For a [child] that tells a screen reader the same.
  final bool excludeFromSemantics;
  final TooltipLook look;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final place = useMemoized(CardPlace.new);
    if (message.isEmpty || !TooltipVisibility.of(context)) return child;
    final command = this.command;
    final keys =
        command != null &&
        !usesTouch &&
        ref.watch(keyBindingsProvider).hintsOf(command).isNotEmpty;
    return RawTooltip(
      key: state,
      semanticsTooltip: excludeFromSemantics ? null : message.withoutCodeMarks,
      hoverDelay: look.waits ?? cardAfter,
      touchDelay: look.stays ?? const Duration(milliseconds: 1500),
      triggerMode: trigger,
      ignorePointer: true,
      animationStyle: const AnimationStyle(
        duration: cardComes,
        reverseDuration: cardGoes,
      ),
      positionDelegate: (at) => place.beside(
        Rect.fromCenter(
          center: at.target,
          width: at.targetSize.width,
          height: at.targetSize.height,
        ),
        size: at.tooltipSize,
        window: at.overlaySize,
        side: look.below ?? false ? CardSide.below : CardSide.above,
      ),
      tooltipBuilder: (context, arrival) => ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: CardPlace.widest),
        child: PointingCard(
          place: place,
          arrival: arrival,
          look: look.card,
          child: Padding(
            padding:
                look.padding ??
                EdgeInsets.symmetric(
                  horizontal: context.spacing.space3,
                  vertical: 7,
                ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: context.spacing.space2,
              children: [
                Flexible(
                  child:
                      words ??
                      TextWithCode(
                        message,
                        style: Theme.of(context).textTheme.labelMedium!
                            .copyWith(color: context.colors.contentPrimary)
                            .merge(look.text),
                      ),
                ),
                if (keys) CommandKeysDisplay(command, size: 11),
              ],
            ),
          ),
        ),
      ),
      child: child,
    );
  }
}

/// How a [Tooltip] may differ where a creator asks for it.
@immutable
final class TooltipLook {
  const TooltipLook({
    this.card = const PointingCardLook(),
    this.text,
    this.padding,
    this.waits,
    this.stays,
    this.below,
  });

  final PointingCardLook card;
  final TextStyle? text;
  final EdgeInsetsGeometry? padding;

  /// How long a person points before it comes.
  final Duration? waits;

  /// How long it stays after a touch.
  final Duration? stays;

  /// Whether it stands below while there is room.
  final bool? below;
}

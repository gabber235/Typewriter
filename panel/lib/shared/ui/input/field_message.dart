import "package:typewriter_panel/typewriter_panel.dart";

/// What stands below a field: what is wrong with it, or else its help.
///
/// Room opens first and the words settle in it, so nothing is ever cut off by
/// an edge that still moves. Leaving goes the other way around.
class FieldMessage extends HookWidget {
  const FieldMessage({
    required this.look,
    this.count,
    this.enabled = true,
    super.key,
  });

  final FieldLook look;

  /// How much of the allowed length is used, such as "12/40".
  final String? count;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final surface = Surface.colorOf(context);
    final said = switch (look) {
      FieldLook(:final error?) => _Said(
        error,
        icon: Icons.error_rounded,
        color: context.colors.contentDanger.readableOn(surface),
        urgent: true,
      ),
      FieldLook(:final warning?) => _Said(
        warning,
        icon: Icons.warning_rounded,
        color: context.colors.contentWarning.readableOn(surface),
      ),
      FieldLook(:final help?) => _Said(
        help,
        color: helperTextStyleOf(context)
            .resolve({if (!enabled) WidgetState.disabled})
            .color!,
      ),
      _ => null,
    };
    final present = said != null || count != null;
    final arrival = useAnimationController(
      duration: const Duration(milliseconds: 260),
      reverseDuration: const Duration(milliseconds: 180),
      initialValue: present ? 1 : 0,
    );
    useEffect(() {
      if (still) {
        arrival.value = present ? 1 : 0;
      } else {
        present ? arrival.forward() : arrival.reverse();
      }
      return null;
    }, [present, still]);
    // It keeps its words while it leaves.
    final last = useRef((said, count));
    if (present) last.value = (said, count);
    final (words, length) = last.value;

    return AnimatedBuilder(
      animation: arrival,
      builder: (context, child) {
        if (arrival.isDismissed) return const SizedBox(width: double.infinity);
        final room = const Interval(
          0,
          0.65,
          curve: Curves.easeOutCubic,
        ).transform(arrival.value);
        final seen = const Interval(
          0.35,
          1,
          curve: Curves.easeOut,
        ).transform(arrival.value);
        return ClipRect(
          clipper: const _BelowOnly(),
          child: Align(
            alignment: Alignment.topLeft,
            heightFactor: room,
            child: Opacity(
              opacity: seen,
              child: Transform.translate(
                offset: Offset(0, -5 * (1 - seen)),
                child: child,
              ),
            ),
          ),
        );
      },
      child: Padding(
        padding: const EdgeInsets.fromLTRB(2, 6, 2, 0),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 6,
          children: [
            Expanded(
              child: AnimatedSize(
                duration: still
                    ? Duration.zero
                    : const Duration(milliseconds: 180),
                curve: Curves.easeOutCubic,
                alignment: Alignment.topLeft,
                child: AnimatedSwitcher(
                  duration: still
                      ? Duration.zero
                      : const Duration(milliseconds: 160),
                  layoutBuilder: (current, previous) => Stack(
                    children: [
                      // What leaves gives no size, so the field below moves
                      // once.
                      for (final child in previous)
                        Positioned(top: 0, left: 0, right: 0, child: child),
                      ?current,
                    ],
                  ),
                  child: words == null
                      ? const SizedBox(width: double.infinity)
                      : _Words(words, key: ValueKey(words.text)),
                ),
              ),
            ),
            if (length != null)
              Text(
                length,
                style: Theme.of(context).textTheme.bodySmall!
                    .copyWith(color: context.colors.contentSecondary),
              ),
          ],
        ),
      ),
    );
  }
}

@immutable
final class _Said {
  const _Said(this.text, {required this.color, this.icon, this.urgent = false});

  final String text;
  final Color color;
  final IconData? icon;

  /// Whether a screen reader says it at once.
  final bool urgent;
}

class _Words extends StatelessWidget {
  const _Words(this.said, {super.key});

  final _Said said;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 6,
    children: [
      if (said.icon case final icon?)
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Icon(icon, size: 14, color: said.color),
        ),
      Expanded(
        child: Semantics(
          container: true,
          liveRegion: said.urgent,
          child: Text(
            said.text,
            style: Theme.of(context).textTheme.bodySmall!
                .copyWith(color: said.color),
          ),
        ),
      ),
    ],
  );
}

/// Cuts off what is below the room, not the glow of the field beside it.
class _BelowOnly extends CustomClipper<Rect> {
  const _BelowOnly();

  @override
  Rect getClip(Size size) => Rect.fromLTRB(-8, -8, size.width + 8, size.height);

  @override
  bool shouldReclip(_BelowOnly old) => false;
}

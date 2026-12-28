import "package:typewriter_panel/typewriter_panel.dart";

/// How a service or runtime is doing, in words and as a tone.
@immutable
final class ServiceHealth {
  const ServiceHealth(this.label, this.tone, {this.repeats = false});

  final String label;
  final StatusTone tone;

  /// Whether the card it is on tells the same already, such as that its host is
  /// offline or failed as well.
  final bool repeats;

  bool get needsAttention =>
      tone == StatusTone.warning || tone == StatusTone.error;
}

/// The mark of a [ServiceKind], gray while nothing runs.
class ServiceKindMark extends StatelessWidget {
  const ServiceKindMark(
    this.kind, {
    this.size = 32,
    this.quiet = false,
    super.key,
  });

  final ServiceKind kind;
  final double size;
  final bool quiet;

  @override
  Widget build(BuildContext context) {
    final under = Surface.colorOf(context);
    final color = quiet ? context.colors.offline : kind.color;
    final fill = Color.alphaBlend(color.withValues(alpha: 0.2), under);
    return Bone(
      radius: size * 0.3,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(size * 0.3),
        ),
        child: SizedBox.square(
          dimension: size,
          child: Icon(
            kind.icon,
            size: size * 0.62,
            color: color.readableOn(fill, contrast: 4.5),
          ),
        ),
      ),
    );
  }
}

/// The sign of a [ServiceKind] without a surface, for a card that has many.
class ServiceKindGlyph extends StatelessWidget {
  const ServiceKindGlyph(
    this.kind, {
    required this.size,
    this.quiet = false,
    super.key,
  });

  final ServiceKind kind;
  final double size;
  final bool quiet;

  @override
  Widget build(BuildContext context) {
    final color = quiet ? context.colors.offline : kind.color;
    return Bone(
      radius: size * 0.3,
      child: Icon(
        kind.icon,
        size: size,
        color: color.readableOn(Surface.colorOf(context), contrast: 3),
      ),
    );
  }
}

/// One service on its own: its name first, then what it is and how it does.
///
/// Leaves its lower part free for the [ServicePart]s that stand on it.
class ServiceCard extends StatelessWidget {
  const ServiceCard({
    required this.kind,
    required this.name,
    required this.description,
    required this.health,
    super.key,
  });

  final ServiceKind kind;
  final String name;
  final String description;
  final ServiceHealth health;

  static const headHeight = 66.0;

  @override
  Widget build(BuildContext context) {
    final texts = context.theme.textTheme;
    final secondary = Surface.secondaryForegroundOf(context);
    return Align(
      alignment: Alignment.topCenter,
      child: SizedBox(
        height: headHeight,
        child: Padding(
          padding: EdgeInsets.only(left: context.spacing.space4, right: 14),
          child: Row(
            spacing: context.spacing.space3,
            children: [
              ServiceKindGlyph(kind, size: 20, quiet: health.tone.quiet),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: texts.titleSmall?.copyWith(
                        color: health.tone.quiet ? secondary : null,
                      ),
                    ),
                    Text(
                      description,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: texts.bodySmall?.copyWith(color: secondary),
                    ),
                  ],
                ),
              ),
              ServiceStatus(health),
            ],
          ),
        ),
      ),
    );
  }
}

/// What runs on a host, in a row of the card of that host.
class ServicePart extends StatelessWidget {
  const ServicePart({
    required this.kind,
    required this.name,
    required this.health,
    super.key,
  });

  final ServiceKind kind;
  final String name;
  final ServiceHealth health;

  @override
  Widget build(BuildContext context) => Padding(
    // Its sign and its name stand below those of the card.
    padding: const EdgeInsets.only(left: 10, right: 6),
    child: Row(
      spacing: 14,
      children: [
        ServiceKindGlyph(kind, size: 16, quiet: health.tone.quiet),
        Expanded(
          child: Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.theme.textTheme.labelMedium?.copyWith(
              color: health.needsAttention
                  ? null
                  : Surface.secondaryForegroundOf(context),
            ),
          ),
        ),
        ServiceStatus(
          health,
          told: !health.repeats && health.tone != StatusTone.active,
        ),
      ],
    ),
  );
}

/// How something does at the end of its row, with the marks below each other.
/// What runs well is only a small dot, so the rest is what a person reads.
class ServiceStatus extends StatelessWidget {
  const ServiceStatus(this.health, {this.told = true, super.key});

  final ServiceHealth health;

  /// Whether it says anything. One dot is enough for a card on which all is
  /// well.
  final bool told;

  @override
  Widget build(BuildContext context) {
    final well = health.tone == StatusTone.active;
    final color = health.tone.color(context);
    Duration time(int milliseconds) => MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : Duration(milliseconds: milliseconds);
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 6,
      children: [
        AnimatedSwitcher(
          duration: time(220),
          child: well || !told
              ? const SizedBox.shrink()
              : Text(
                  health.label,
                  key: ValueKey(health.label),
                  maxLines: 1,
                  style: context.theme.textTheme.labelSmall?.copyWith(
                    color: health.needsAttention
                        ? color.readableOn(
                            Surface.colorOf(context),
                            contrast: 4.7,
                          )
                        : Surface.secondaryForegroundOf(context),
                  ),
                ),
        ),
        AnimatedOpacity(
          opacity: told ? 1 : 0,
          // Its ripple is seen when it comes back.
          duration: time(900),
          curve: Curves.easeInQuad,
          child: AnimatedScale(
            scale: well ? 0.72 : 1,
            duration: time(220),
            child: StatusMark(
              tone: health.tone,
              color: well ? color.withValues(alpha: 0.6) : null,
            ),
          ),
        ),
      ],
    );
  }
}

/// The surface of a [ServiceCard] or a [ServicePart], which a person can
/// select. Only what needs attention has a color.
class ServiceSurface extends StatelessWidget {
  const ServiceSurface({
    required this.color,
    required this.radius,
    required this.child,
    this.tone,
    this.selected = false,
    this.focused = false,
    this.lifted = false,
    super.key,
  });

  /// What it lies on, or its own color while it is [lifted].
  final Color color;
  final double radius;
  final StatusTone? tone;
  final bool selected;
  final bool focused;

  /// Whether it lies above the page and casts a light shadow.
  final bool lifted;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final corners = BorderRadius.circular(radius);
    final alarm = switch (tone) {
      StatusTone.warning => colors.warning.withValues(alpha: 0.1),
      StatusTone.error => colors.danger.withValues(alpha: 0.13),
      _ => null,
    };
    final fill = selected
        ? colors.selectionContainer
        : alarm == null
        ? color
        : Color.alphaBlend(alarm, color);
    return AnimatedContainer(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 220),
      decoration: BoxDecoration(
        // Without a reason of its own it shows the card below it.
        color: lifted || selected || alarm != null
            ? fill
            : fill.withValues(alpha: 0),
        borderRadius: corners,
        boxShadow: [
          if (lifted)
            BoxShadow(
              color: colors.shadow.withValues(alpha: 0.1),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
        ],
      ),
      foregroundDecoration: BoxDecoration(
        borderRadius: corners,
        border: Border.fromBorderSide(
          FocusHighlight.focusBorder(
            context,
            focused ? FocusType.focus : FocusType.none,
          ),
        ),
      ),
      child: Shine(
        borderRadius: corners,
        child: Surface(
          color: fill,
          foreground: colors.contentPrimary,
          secondaryForeground: colors.contentSecondary,
          child: child,
        ),
      ),
    );
  }
}

import "package:typewriter_panel/typewriter_panel.dart";

/// How a service or runtime is doing, in words and as a tone.
@immutable
final class ServiceHealth {
  const ServiceHealth(this.label, this.tone);

  final String label;
  final StatusTone tone;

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
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: SizedBox(
      height: headHeight,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: context.spacing.space3),
        child: Row(
          spacing: 10,
          children: [
            ServiceKindMark(kind, quiet: health.tone.quiet),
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
                    style: context.theme.textTheme.titleSmall,
                  ),
                  _WithStatus(
                    health: health,
                    child: Text(
                      description,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.theme.textTheme.bodySmall?.copyWith(
                        color: Surface.secondaryForegroundOf(context),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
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
    padding: EdgeInsets.only(left: 9, right: context.spacing.space1),
    child: Row(
      spacing: 9,
      children: [
        ServiceKindMark(kind, size: 22, quiet: health.tone.quiet),
        Expanded(
          child: _WithStatus(
            health: health,
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.theme.textTheme.labelMedium,
            ),
          ),
        ),
      ],
    ),
  );
}

/// Every status of a card begins at the same place, so they read as a column.
class _WithStatus extends StatelessWidget {
  const _WithStatus({required this.health, required this.child});

  final ServiceHealth health;
  final Widget child;

  @override
  Widget build(BuildContext context) => Row(
    spacing: context.spacing.space2,
    children: [
      Expanded(child: child),
      SizedBox(
        width: 106,
        child: StatusIndicator(tone: health.tone, label: health.label),
      ),
    ],
  );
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
      StatusTone.warning => colors.warning.withValues(alpha: 0.13),
      StatusTone.error => colors.danger.withValues(alpha: 0.16),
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
        color: fill,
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

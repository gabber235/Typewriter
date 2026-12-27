import "package:typewriter_panel/typewriter_panel.dart";

/// Space between the edge of a menu and its entries.
const menuPadding = 5.0;

/// The raised surface every menu and popup floats on. Its fill and shadow set
/// it apart from the page, so it has no border.
class MenuSurface extends StatelessWidget {
  const MenuSurface({required this.child, this.color, this.shape, super.key});

  static const borderRadius = BorderRadius.all(Radius.circular(10));

  final Widget child;

  /// Replace the look of every other menu.
  final Color? color;
  final OutlinedBorder? shape;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final fill = color ?? colors.surfaceRaised;
    final shape =
        this.shape ?? const RoundedRectangleBorder(borderRadius: borderRadius);
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: fill,
        shape: shape,
        shadows: [
          BoxShadow(
            color: colors.shadow.withValues(alpha: 0.18),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
          BoxShadow(
            color: colors.shadow.withValues(alpha: 0.12),
            blurRadius: 4,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      child: ClipPath(
        clipper: ShapeBorderClipper(shape: shape),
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

/// Names the entries below it.
class MenuHeading extends StatelessWidget {
  const MenuHeading({required this.label, this.icon, this.color, super.key});

  final String label;
  final Widget? icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final ink =
        color?.readableOn(
          context.colors.surfaceRaised,
          contrast: identityTextContrast,
        ) ??
        context.colors.contentSecondary;
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: context.spacing.space2,
        vertical: menuPadding,
      ),
      child: IconTheme(
        data: IconThemeData(size: 14, color: ink),
        child: Row(
          spacing: 6,
          children: [
            ?icon,
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelSmall
                    ?.copyWith(color: ink),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Separates groups of entries.
class MenuDivider extends StatelessWidget {
  const MenuDivider({super.key});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: menuPadding),
    child: SizedBox(
      height: 1,
      child: ColoredBox(color: context.colors.borderSubtle),
    ),
  );
}

/// How the entry looks that a person is at.
enum MenuRowLook {
  /// Light falls on it where the pointer is, like on everything clickable.
  lit,

  /// It rises out of the menu, like a button.
  raised,
}

/// Chooses the [MenuRowLook] below it.
class MenuRowLooks extends InheritedWidget {
  const MenuRowLooks({required this.look, required super.child, super.key});

  final MenuRowLook look;

  static MenuRowLook of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MenuRowLooks>()?.look ??
      MenuRowLook.lit;

  @override
  bool updateShouldNotify(MenuRowLooks old) => old.look != look;
}

/// How one entry of a menu looks. The menu around it owns the highlight, the
/// input and what assistive technology hears.
class MenuRow extends StatelessWidget {
  const MenuRow({
    required this.label,
    this.content,
    this.icon,
    this.reserveIcon = false,
    this.color,
    this.enabled = true,
    this.highlighted = false,
    this.ring = false,
    this.checked = false,
    this.trailing,
    super.key,
  });

  final String label;

  /// Drawn instead of [label], for an entry that looks like what it stands for.
  final Widget? content;
  final Widget? icon;

  /// Keeps the space of an icon, so labels line up with entries that have one.
  final bool reserveIcon;
  final Color? color;
  final bool enabled;
  final bool highlighted;

  /// Whether the keyboard is on it.
  final bool ring;
  final bool checked;

  /// Shown after the label. It takes the ink of the icon.
  final Widget? trailing;

  static double get _minHeight => usesTouch ? 44 : 32;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final color = this.color;
    final background = highlighted
        ? Color.alphaBlend(
            (color ?? colors.contentPrimary).withValues(
              alpha: color == null ? 0.09 : 0.14,
            ),
            colors.surfaceRaised,
          )
        : colors.surfaceRaised;
    final Color ink;
    final Color iconInk;
    if (!enabled) {
      ink = iconInk = colors.contentDisabled;
    } else if (color != null) {
      ink = iconInk = color.readableOn(
        background,
        contrast: identityTextContrast,
      );
    } else {
      ink = colors.contentPrimary;
      iconInk = highlighted ? colors.contentPrimary : colors.contentSecondary;
    }

    const radius = BorderRadius.all(Radius.circular(6));
    final raised =
        highlighted && MenuRowLooks.of(context) == MenuRowLook.raised;
    final still = MediaQuery.disableAnimationsOf(context);
    return AnimatedContainer(
      duration: still ? Duration.zero : const Duration(milliseconds: 110),
      curve: Curves.easeOut,
      transform: Matrix4.translationValues(0, raised ? -1.5 : 0, 0),
      decoration: BoxDecoration(
        color: highlighted ? background : background.withValues(alpha: 0),
        borderRadius: radius,
        boxShadow: [
          if (raised) ...[
            BoxShadow(
              color: Color.lerp(background, colors.shadow, 0.4)!,
              offset: const Offset(0, 2),
            ),
            BoxShadow(
              color: colors.shadow.withValues(alpha: 0.3),
              blurRadius: 8,
              offset: const Offset(0, 4),
            ),
          ],
        ],
      ),
      foregroundDecoration: BoxDecoration(
        borderRadius: radius,
        border: ring
            ? Border.all(color: colors.focusRing, width: 2)
            : Border.all(
                color: colors.focusRing.withValues(alpha: 0),
                width: 2,
              ),
      ),
      child: Shine(
        active: enabled,
        borderRadius: radius,
        color: color?.withValues(alpha: 0.34),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: _minHeight),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: context.spacing.space2,
              vertical: menuPadding,
            ),
            child: IconTheme(
              data: IconThemeData(size: 18, color: iconInk),
              child: Row(
                children: [
                  if (reserveIcon || icon != null) ...[
                    SizedBox.square(dimension: 18, child: icon),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    child: DefaultTextStyle.merge(
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelMedium
                          ?.copyWith(color: ink),
                      child: content ?? Text(label),
                    ),
                  ),
                  if (trailing case final trailing?) ...[
                    SizedBox(width: context.spacing.space5),
                    DefaultTextStyle.merge(
                      style: Theme.of(context).textTheme.labelSmall
                          ?.copyWith(color: iconInk),
                      child: trailing,
                    ),
                  ],
                  if (checked) ...[
                    SizedBox(width: context.spacing.space3),
                    Icones(
                      MaterialSymbols.check,
                      size: 18,
                      color: colors.contentBrand,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

import "package:typewriter_panel/typewriter_panel.dart";

enum _AdmonitionKind { info, success, warning, danger }

/// A message that belongs to the place it stands in, and stays there.
///
/// For something that just happened, see [Notices].
///
/// The text and icon share one tint of the color of its kind, adjusted where
/// needed to stay readable on the fill as it composes with the surface behind
/// it.
class Admonition extends StatelessWidget {
  const Admonition.info({
    required this.child,
    this.icon = const Icones(MaterialSymbols.info_rounded),
    super.key,
  }) : _kind = _AdmonitionKind.info;

  const Admonition.success({
    required this.child,
    this.icon = const Icones(MaterialSymbols.check_circle_rounded),
    super.key,
  }) : _kind = _AdmonitionKind.success;

  const Admonition.warning({
    required this.child,
    this.icon = const Icones(Ph.warning_fill),
    super.key,
  }) : _kind = _AdmonitionKind.warning;

  const Admonition.danger({
    required this.child,
    this.icon = const Icones(Ph.warning_octagon_fill),
    super.key,
  }) : _kind = _AdmonitionKind.danger;

  final _AdmonitionKind _kind;
  final Widget icon;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final color = switch (_kind) {
      _AdmonitionKind.info => context.colors.info,
      _AdmonitionKind.success => context.colors.success,
      _AdmonitionKind.warning => context.colors.warning,
      _AdmonitionKind.danger => context.colors.danger,
    };
    return SurfaceContainer(
      duration: const Duration(milliseconds: 500),
      decoration: BoxDecoration(
        color: color.withValues(alpha: color.a * 0.14),
        borderRadius: context.shapes.mediumBorderRadius,
      ),
      foregroundFor: (context, background) =>
          _foreground(context, color, background),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
        child: Row(
          children: [
            icon,
            SizedBox(width: context.spacing.space3),
            Flexible(
              child: Builder(
                builder: (context) => DefaultTextStyle.merge(
                  style: Theme.of(context).textTheme.titleSmall,
                  child: child,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Color _foreground(BuildContext context, Color color, Color background) {
    final colors = context.colors;
    // Red turns pink well before other hues look bright on a dark surface.
    final (tint, contrast) = switch (_kind) {
      _AdmonitionKind.info => (colors.contentInfo, 4.5),
      _AdmonitionKind.success => (colors.contentSuccess, 4.5),
      _AdmonitionKind.warning => (colors.contentWarning, 4.5),
      _AdmonitionKind.danger => (color, context.isDarkMode ? 7.5 : 4.7),
    };
    return tint.readableOn(background, contrast: contrast);
  }
}

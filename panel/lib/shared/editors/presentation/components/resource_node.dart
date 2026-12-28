import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// A resource on a graph: its icon in its accent, its name, and under that the
/// one [fact] that tells what it does, or its [kind] while there is none.
///
/// All of them stand on the same ground, so the accent tells kinds apart and
/// the ring tells what is selected. Its state comes from the nearest
/// [PresentationInteractionScope].
class ResourceNode extends StatelessWidget {
  const ResourceNode({
    required this.appearance,
    required this.kind,
    this.fact,
    this.problems = const [],
    super.key,
  });

  final skir.ResourceAppearance appearance;
  final String kind;
  final String? fact;

  /// What is wrong with it, in words.
  final List<String> problems;

  /// What every card stands out with from the canvas.
  static Color groundOf(BuildContext context) => context.isDarkMode
      ? context.colors.surfaceRaised
      : context.colors.surface;

  static const _corners = BorderRadius.all(Radius.circular(10));

  @override
  Widget build(BuildContext context) {
    final interaction = PresentationInteractionScope.of(context);
    final colors = context.colors;
    final accent = appearance.accentColor;
    final raised = interaction.hovered && !interaction.disabled;
    final ring = switch (interaction) {
      _ when interaction.dropRejected => colors.danger,
      _ when interaction.dropAccepted || interaction.selected =>
        colors.selection,
      _ when interaction.focused => colors.focusRing,
      _ when interaction.routed => colors.selection.withValues(alpha: 0.5),
      _ => null,
    };
    return Semantics(
      label: appearance.label,
      hint: [fact ?? kind, ...problems].join(". "),
      excludeSemantics: true,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        curve: Curves.easeOut,
        decoration: BoxDecoration(
          color: groundOf(context),
          borderRadius: _corners,
          boxShadow: [
            BoxShadow(
              color: colors.shadow.withValues(alpha: raised ? 0.16 : 0.08),
              blurRadius: raised ? 14 : 6,
              offset: Offset(0, raised ? 4 : 1.5),
            ),
          ],
        ),
        foregroundDecoration: BoxDecoration(
          borderRadius: _corners,
          border: Border.all(
            color: ring ?? colors.selection.withValues(alpha: 0),
            width: 2,
          ),
        ),
        child: Shine(
          active: !interaction.disabled,
          borderRadius: _corners,
          child: LayoutBuilder(
            builder: (context, constraints) =>
                _content(context, constraints.biggest, accent),
          ),
        ),
      ),
    );
  }

  Widget _content(BuildContext context, Size size, Color accent) {
    final colors = context.colors;
    final dark = context.isDarkMode;
    final text = context.theme.textTheme;
    final tall = size.height >= 84;
    final tile = min(min(size.width, size.height) - 14, 34).toDouble();
    final icon = Container(
      width: tile,
      height: tile,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: Color.alphaBlend(
          accent.withValues(alpha: dark ? 0.26 : 0.16),
          groundOf(context),
        ),
        borderRadius: BorderRadius.circular(7),
      ),
      child: ResourceIcon(
        icon: appearance.icon,
        // The accent is chosen for a surface, so it moves towards the text.
        color: Color.lerp(accent, colors.contentPrimary, dark ? 0.3 : 0.18),
        size: tile * 0.6,
      ),
    );
    if (size.width < 96) {
      return Center(
        child: Tooltip(message: appearance.label, child: icon),
      );
    }
    final under = fact ?? kind;
    final nameStyle = text.bodyMedium?.copyWith(
      fontSize: 13,
      height: 1.25,
      fontVariations: const [.weight(600)],
      color: colors.contentPrimary,
    );
    // A name that is known whole says more than a name and a fact that are
    // both cut.
    final room = size.width - 28 - tile - (problems.isEmpty ? 0 : 28);
    final measured = TextPainter(
      text: TextSpan(text: appearance.label, style: nameStyle),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    // Enlarged text keeps the name whole in height and leaves the rest out.
    final free = size.height - 11;
    final line = measured.height;
    final long = measured.width > room && line * 2 <= free;
    final underneath =
        !long &&
        line + MediaQuery.textScalerOf(context).scale(12) * 1.3 <= free;
    measured.dispose();
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(8, 6, 10, 6),
      child: Row(
        spacing: 10,
        crossAxisAlignment: tall
            ? CrossAxisAlignment.start
            : CrossAxisAlignment.center,
        children: [
          icon,
          Expanded(
            // What a person enlarges must not break the card, which has the
            // height of its cells.
            child: ClipRect(
              child: OverflowBox(
                alignment: tall
                    ? AlignmentDirectional.topStart
                    : AlignmentDirectional.centerStart,
                fit: OverflowBoxFit.deferToChild,
                maxHeight: double.infinity,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      // Words of a name may stand on their own line.
                      long
                          ? appearance.label.replaceAll("_", "_\u200b")
                          : appearance.label,
                      maxLines: long ? 2 : 1,
                      overflow: TextOverflow.ellipsis,
                      style: nameStyle,
                    ),
                    if (underneath || tall)
                      Text(
                        under,
                        maxLines: tall ? 3 : 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.bodySmall?.copyWith(
                          fontSize: 12,
                          height: 1.3,
                          color: colors.contentSecondary,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          if (problems.isNotEmpty)
            Tooltip(
              message: problems.join("\n"),
              child: Icones(
                "material-symbols:error-rounded",
                color: colors.contentDanger,
                size: 18,
              ),
            ),
        ],
      ),
    );
  }
}

import "package:typewriter_panel/typewriter_panel.dart";

/// A page with the [XRayKey] over it while there is an [xray].
class XRayKeyed extends StatelessWidget {
  const XRayKeyed({
    required this.xray,
    required this.onClear,
    required this.child,
    super.key,
  });

  final PageXRay? xray;
  final VoidCallback onClear;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final xray = this.xray;
    final happened = xray?.paths.isNotEmpty ?? false;
    return Stack(
      fit: StackFit.passthrough,
      children: [
        child,
        Positioned(
          top: context.spacing.space3,
          left: 0,
          right: 0,
          child: AnimatedSwitcher(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 260),
            child: xray == null
                ? null
                : Center(
                    child: XRayKey(
                      player: xray.player,
                      holds: xray.states.values.any((it) => it.holds),
                      happened: happened,
                      onClear: onClear,
                    ),
                  ),
          ),
        ),
      ],
    );
  }
}

/// What the two lights of the X-ray mean, in two words over the page, and the
/// button that clears what happened. Pointing at a word tells the rest. While
/// there is no light it tells that the X-ray is on, as nothing else does.
class XRayKey extends StatelessWidget {
  const XRayKey({
    required this.player,
    required this.holds,
    required this.happened,
    required this.onClear,
    super.key,
  });

  final String player;

  /// Whether anything on the page is so now, and whether anything happened.
  final bool holds;
  final bool happened;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final style = context.theme.textTheme.bodySmall!.copyWith(
      color: FilmColors.bone,
      fontSize: 13,
      height: 1.2,
    );
    Widget word(XRayMeaning meaning, String word, String tells, bool there) =>
        Tooltip(
          message: tells,
          child: AnimatedOpacity(
            opacity: there ? 1 : 0.6,
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 200),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 7,
                children: [
                  XRaySign(meaning, color: FilmColors.bone),
                  Text(word, style: style),
                ],
              ),
            ),
          ),
        );
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.4,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: FilmColors.card,
          borderRadius: context.shapes.largeBorderRadius,
          boxShadow: const [
            BoxShadow(
              color: FilmColors.shadow,
              offset: Offset(0, 2),
              blurRadius: 10,
            ),
          ],
        ),
        child: Padding(
          padding: EdgeInsets.all(context.spacing.space1),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!holds && !happened)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 7,
                  ),
                  child: Text("X-ray is on, nothing to show", style: style),
                )
              else ...[
                word(
                  XRayMeaning.now,
                  "Now",
                  "A card that is lit up is true for $player at this moment. "
                      "The light goes out when that ends.",
                  holds,
                ),
                word(
                  XRayMeaning.happened,
                  "Happened",
                  "A card with an outline did something for $player. The outline "
                      "stays until the same thing begins again, or until you "
                      "clear it.",
                  happened,
                ),
                if (happened)
                  Pressable(
                    label: "Clear what happened",
                    tooltip: "Clear what happened on this page",
                    command: GeneralCommands.clearXRay,
                    radius: 8,
                    color: FilmColors.bone,
                    fill: FilmColors.bone.withValues(alpha: 0.12),
                    onPressed: onClear,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      child: Text("Clear", style: style.strong),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

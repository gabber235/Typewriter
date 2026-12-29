import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// A named timeline element its user can drag to new frames, select and open.
///
/// Segments get [TimelineSegmentSurface], so dragging the body moves them and
/// dragging an edge resizes them; keyframes get [TimelineKeyframeSurface].
/// With a [selectableId] the cue is a [Selector]: a tap selects and focuses
/// it, which lets the timeline's keyboard move and resize modes act on it,
/// and a double tap opens it. Without one, a tap opens it. The cue reads as
/// its name to assistive technology. Committing the frames stays with the
/// timeline's caller.
///
/// A name that does not fit on the cue stands in the free room behind it. Where
/// there is none only the icon is left, and pointing at the cue tells the name.
///
/// While a timeline move or resize mode is active, the arrow keys on a
/// focused cue drive that mode instead of the cue's closed context menu,
/// which would otherwise take them for focus traversal.
class TimelineCue extends HookConsumerWidget {
  const TimelineCue({
    required this.data,
    required this.appearance,
    required this.kind,
    this.selectableId,
    this.onOpen,
    super.key,
  });

  final TimelineElementBuildData data;
  final skir.ResourceAppearance appearance;
  final String kind;

  /// What selecting the cue selects; its id must be the element's
  /// [TimelineIdentifier] id. Null leaves the cue unselectable.
  final SelectableIdentifier? selectableId;

  /// Opens what the cue stands for; null when the cue opens nothing.
  final VoidCallback? onOpen;

  static const _icon = 18.0;
  static const _before = 8.0;
  static const _between = 7.0;

  /// The shortest a name may be cut to and still say something.
  static const _shortest = 64.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final focus = useFocusNode();
    // A drag goes on while the tooltip around the cue comes and goes.
    final body = useGlobalKey();
    final id = selectableId;
    if (id == null) {
      return GestureDetector(onTap: onOpen, child: _cue(context, false, body));
    }
    return Selector(
      selectableId: id,
      focusNode: focus,
      onDoubleTap: onOpen,
      builder: (selected, focused, _) =>
          _cue(context, selected || focused, body),
    );
  }

  // ignore: avoid_positional_boolean_parameters
  Widget _cue(BuildContext context, bool highlighted, GlobalKey body) {
    final colors = context.colors;
    final accent = appearance.accentColor;
    // Only what is selected or held has a ring.
    final strong = data.isPrimaryPreview || highlighted;
    final outlineColor = strong ? colors.selection : accent;
    final outlineWidth = strong ? 2.0 : 0.0;
    final ink = Color.lerp(
      accent,
      colors.contentPrimary,
      context.isDarkMode ? 0.3 : 0.18,
    )!;
    final style = context.theme.textTheme.bodyMedium?.copyWith(
      fontSize: 13,
      height: 1.2,
      fontVariations: const [.weight(600)],
      color: colors.contentPrimary,
    );
    final words = Text(
      appearance.name,
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
    final measured = TextPainter(
      text: TextSpan(text: appearance.name, style: style),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final whole = measured.width.ceilToDouble() + 1;
    measured.dispose();
    final width = data.placed.rect.width;
    final icon = ResourceIcon(icon: appearance.icon, color: ink, size: _icon);

    final segment = data.element is TimelineSegment;
    // What holds others is their ground, and what is in it stands out from it.
    final fill =
        (data.element.hasChildren
            ? 0.14
            : data.element.parentId == null
            ? 0.24
            : 0.34) +
        (data.isPreview || strong ? 0.12 : 0);
    final shown = data.placed.shownFrom;
    final free = width - shown - _before - _icon - _between - _before;
    final inside = segment && free >= min(whole, _shortest);
    final behind = data.placed.around.roomAfter - _between - _before;
    final outside = !inside && behind >= min(whole, _shortest);
    final surface = segment
        ? TimelineSegmentSurface(
            data: data,
            fillColor: Color.alphaBlend(
              accent.withValues(alpha: fill),
              colors.surfaceRaised,
            ),
            outlineColor: outlineColor,
            outlineWidth: outlineWidth,
            gripColor: ink,
            // What it holds stands below its name.
            child: Align(
              alignment: Alignment.topCenter,
              child: SizedBox(
                height: data.style.laneHeight,
                child: inside
                    ? Padding(
                        padding: EdgeInsets.only(
                          left: shown + _before,
                          right: _before,
                        ),
                        child: Row(
                          spacing: _between,
                          children: [
                            icon,
                            Expanded(child: words),
                          ],
                        ),
                      )
                    : width >= _icon + 4
                    ? Center(child: icon)
                    : const SizedBox.shrink(),
              ),
            ),
          )
        : TimelineKeyframeSurface(
            data: data,
            fillColor: ink,
            outlineColor: outlineColor,
            outlineWidth: outlineWidth,
            child: const SizedBox.expand(),
          );
    // The cue reads as its name alone whatever its surface draws inside;
    // the plane gives every element its own node, so the name merges into
    // the cue's focus node when it is selectable.
    final readable = inside ? free >= whole : outside && behind >= whole;
    final cue = ExcludeSemantics(
      key: body,
      child: Stack(
        clipBehavior: Clip.none,
        fit: StackFit.expand,
        children: [
          surface,
          if (outside)
            Positioned(
              left: width + (segment ? _between : 0),
              top: 0,
              height: data.style.laneHeight,
              width: min(whole, behind),
              child: IgnorePointer(
                child: Align(alignment: Alignment.centerLeft, child: words),
              ),
            ),
        ],
      ),
    );
    return Semantics(
      label: appearance.name,
      child: readable || data.isPreview
          ? cue
          : Tooltip(
              message: appearance.name,
              excludeFromSemantics: true,
              child: cue,
            ),
    );
  }
}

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
/// Room below the name goes to the [summary], or to its [body] once that fits. A
/// cue that is too low for its name is a mark in the one that holds it.
///
/// While a timeline move or resize mode is active, the arrow keys on a
/// focused cue drive that mode instead of the cue's closed context menu,
/// which would otherwise take them for focus traversal.
class TimelineCue extends HookConsumerWidget {
  const TimelineCue({
    required this.data,
    required this.appearance,
    this.summary,
    this.body,
    this.selectableId,
    this.onOpen,
    super.key,
  });

  final TimelineElementBuildData data;
  final skir.ResourceAppearance appearance;

  /// What it does, such as the words of a line that is spoken.
  final String? summary;

  /// How its type draws itself, which takes the place of the name and the
  /// [summary] when the cue is tall. Null for a type that leaves that to the panel.
  final WidgetBuilder? body;

  /// What selecting the cue selects; its id must be the element's
  /// [TimelineIdentifier] id. Null leaves the cue unselectable.
  final SelectableIdentifier? selectableId;

  /// Opens what the cue stands for; null when the cue opens nothing.
  final VoidCallback? onOpen;

  static const _largestIcon = 18.0;
  static const _before = 8.0;
  static const _between = 7.0;

  /// How long a line takes to come and go.
  static const _change = Duration(milliseconds: 140);

  /// The shortest a name may be cut to and still say something.
  static const _shortest = 64.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final focus = useFocusNode();
    // A drag goes on while the tooltip around the cue comes and goes.
    final surfaceKey = useGlobalKey();
    final id = selectableId;
    if (id == null) {
      return GestureDetector(
        onTap: onOpen,
        child: _cue(context, false, surfaceKey),
      );
    }
    return Selector(
      selectableId: id,
      focusNode: focus,
      onDoubleTap: onOpen,
      builder: (selected, focused, _) =>
          _cue(context, selected || focused, surfaceKey),
    );
  }

  // ignore: avoid_positional_boolean_parameters
  Widget _cue(BuildContext context, bool highlighted, GlobalKey surfaceKey) {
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
    final scaler = MediaQuery.textScalerOf(context);
    final height = data.placed.rowHeight;
    final normal = data.style.lanes.height;
    // It needs a little less when the row is low.
    final nameSize = clampDouble(
      TimelineLanes.nameSize + (height - 24) / 16,
      TimelineLanes.nameSize,
      TimelineLanes.nameSize + 1,
    );
    final nameLine = scaler.scale(nameSize) * TimelineLanes.lineHeight;
    final named = height >= nameLine;
    final iconSize = clampDouble(height - 6, 0, _largestIcon);
    final titleLine = max(nameLine, iconSize);
    // In the middle of a normal row, and nearer to the top of a taller one.
    final titleTop = max(
      0.0,
      min(
        (height - titleLine) / 2,
        max(9.0, (normal - titleLine) / 2 - (height - normal) / 4),
      ),
    );
    final style = context.theme.textTheme.bodyMedium?.copyWith(
      fontSize: nameSize,
      height: TimelineLanes.lineHeight,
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
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    final whole = measured.width.ceilToDouble() + 1;
    measured.dispose();
    final width = data.placed.rect.width;
    final icon = ResourceIcon(
      icon: appearance.icon,
      color: ink,
      size: iconSize,
    );

    final segment = data.element is TimelineSegment;
    // What holds others is their ground, and what is in it stands out from it,
    // most of all when it is only a mark.
    final mark = 1 - clampDouble((height - 6) / 14, 0, 1);
    final fill =
        mark * 0.5 +
        (data.element.hasChildren
            ? 0.14
            : data.element.parentId == null
            ? 0.24
            : 0.34) +
        (data.isPreview || strong ? 0.12 : 0);
    final shown = data.placed.shownFrom;
    final free = width - shown - _before - _largestIcon - _between - _before;
    // A tall one that is narrow has its words below each other instead.
    final stacked =
        segment &&
        free < min(whole, _shortest) &&
        height >= 2.5 * nameLine + 16 &&
        width - shown - 2 * _before >= _shortest * 0.8;
    final inside = named && segment && free >= min(whole, _shortest);
    final behind = data.placed.around.roomAfter - _between - _before;
    final outside =
        named && !inside && !stacked && behind >= min(whole, _shortest);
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
                height: height,
                child: stacked
                    ? _Stacked(
                        from: shown + _before,
                        name: appearance.name,
                        style: style,
                        summary: summary,
                      )
                    : inside
                    ? _Told(
                        from: shown + _before,
                        titleTop: titleTop,
                        titleLine: titleLine,
                        height: height,
                        icon: icon,
                        name: words,
                        summary: summary,
                        body: body,
                      )
                    : AnimatedOpacity(
                        opacity: named && width >= iconSize + 4 ? 1 : 0,
                        duration: _change,
                        child: Padding(
                          padding: EdgeInsets.only(top: titleTop),
                          child: Align(
                            alignment: Alignment.topCenter,
                            child: SizedBox(
                              height: titleLine,
                              child: OverflowBox(
                                maxWidth: _largestIcon,
                                child: Center(child: icon),
                              ),
                            ),
                          ),
                        ),
                      ),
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
      key: surfaceKey,
      child: Stack(
        clipBehavior: Clip.none,
        fit: StackFit.expand,
        children: [
          surface,
          if (outside)
            Positioned(
              left: width + (segment ? _between : 0),
              top: segment ? titleTop : 0,
              height: segment ? titleLine : height,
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

/// The style of what a cue tells below its name.
TextStyle? _summaryStyle(BuildContext context) =>
    context.theme.textTheme.bodySmall?.copyWith(
      fontSize: 12,
      height: 1.3,
      color: context.colors.contentPrimary.withValues(alpha: 0.78),
    );

/// The [name] and the [summary] of a cue over its whole width, without an icon.
class _Stacked extends StatelessWidget {
  const _Stacked({
    required this.from,
    required this.name,
    required this.style,
    required this.summary,
  });

  final double from;
  final String name;
  final TextStyle? style;
  final String? summary;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      from,
      context.spacing.space2,
      TimelineCue._before,
      context.spacing.space2,
    ),
    child: LayoutBuilder(
      builder: (context, room) {
        final scaler = MediaQuery.textScalerOf(context);
        final line =
            (scaler.scale(style?.fontSize ?? 13) * (style?.height ?? 1))
                .ceilToDouble();
        final names = min(2, room.maxHeight ~/ line);
        final below =
            (room.maxHeight - names * line) ~/
            (scaler.scale(12) * 1.3).ceilToDouble();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              name,
              maxLines: names,
              overflow: TextOverflow.ellipsis,
              style: style,
            ),
            if (summary case final summary? when below > 0)
              Text(
                summary,
                maxLines: below,
                overflow: TextOverflow.ellipsis,
                style: _summaryStyle(context),
              ),
          ],
        );
      },
    ),
  );
}

/// The words on a cue: its [name], and below that as much of the [summary] as there
/// is room for.
class _Told extends StatelessWidget {
  const _Told({
    required this.from,
    required this.titleTop,
    required this.titleLine,
    required this.height,
    required this.icon,
    required this.name,
    required this.summary,
    required this.body,
  });

  final double from;
  final double titleTop;
  final double titleLine;
  final double height;
  final Widget icon;
  final Widget name;
  final String? summary;
  final WidgetBuilder? body;

  @override
  Widget build(BuildContext context) {
    const below = 8.0;
    final style = _summaryStyle(context);
    final line = MediaQuery.textScalerOf(context).scale(12) * 1.3;
    final lines = ((height - titleTop - titleLine - below) / line + 0.02)
        .floor();
    final words = summary;
    final own = body;
    final told = own != null && height >= ResourceNode.roomy
        ? Padding(
            key: const ValueKey("body"),
            padding: EdgeInsets.fromLTRB(
              from,
              context.spacing.space2,
              TimelineCue._before,
              context.spacing.space2,
            ),
            child: ClipRect(child: own(context)),
          )
        : Padding(
            key: const ValueKey("name"),
            padding: EdgeInsets.only(
              left: from,
              right: TimelineCue._before,
              top: titleTop,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: titleLine,
                  child: Row(
                    spacing: TimelineCue._between,
                    children: [
                      icon,
                      Expanded(child: name),
                    ],
                  ),
                ),
                if (words != null)
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: TimelineCue._change,
                      layoutBuilder: (now, before) => Stack(
                        fit: StackFit.expand,
                        children: [...before, ?now],
                      ),
                      child: lines <= 0
                          ? const SizedBox.shrink()
                          : Padding(
                              padding: const EdgeInsets.only(
                                left:
                                    TimelineCue._largestIcon +
                                    TimelineCue._between,
                              ),
                              child: Text(
                                words,
                                maxLines: lines,
                                overflow: TextOverflow.ellipsis,
                                style: style,
                              ),
                            ),
                    ),
                  ),
              ],
            ),
          );
    if (own == null) return told;
    return AnimatedSwitcher(
      duration: TimelineCue._change,
      layoutBuilder: (now, before) =>
          Stack(fit: StackFit.expand, children: [...before, ?now]),
      child: told,
    );
  }
}

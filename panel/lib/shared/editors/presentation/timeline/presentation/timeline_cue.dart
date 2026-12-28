import "package:typewriter_panel/typewriter_panel.dart";

/// A labelled timeline element its user can drag to new frames, select and
/// open.
///
/// Segments get [TimelineSegmentSurface], so dragging the body moves them and
/// dragging an edge resizes them; keyframes get [TimelineKeyframeSurface].
/// With a [selectableId] the cue is a [Selector]: a tap selects and focuses
/// it, which lets the timeline's keyboard move and resize modes act on it,
/// and a double tap opens it. Without one, a tap opens it. The cue reads as
/// [label] to assistive technology. Committing the frames stays with the
/// timeline's caller.
///
/// While a timeline move or resize mode is active, the arrow keys on a
/// focused cue drive that mode instead of the cue's closed context menu,
/// which would otherwise take them for focus traversal.
class TimelineCue extends HookConsumerWidget {
  const TimelineCue({
    required this.data,
    required this.label,
    this.selectableId,
    this.onOpen,
    super.key,
  });

  final TimelineElementBuildData data;

  /// The name the user reads on the cue.
  final String label;

  /// What selecting the cue selects; its id must be the element's
  /// [TimelineIdentifier] id. Null leaves the cue unselectable.
  final SelectableIdentifier? selectableId;

  /// Opens what the cue stands for; null when the cue opens nothing.
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final focus = useFocusNode();
    final id = selectableId;
    if (id == null) {
      return GestureDetector(onTap: onOpen, child: _cue(context, false));
    }
    return Selector(
      selectableId: id,
      focusNode: focus,
      onDoubleTap: onOpen,
      builder: (selected, focused, _) => _cue(context, selected || focused),
    );
  }

  // ignore: avoid_positional_boolean_parameters
  Widget _cue(BuildContext context, bool highlighted) {
    final color = data.element.color;
    final strong = data.isPrimaryPreview || highlighted;
    final ground = context.colors.surfaceRaised;
    // Only what is selected or held has a ring. The bar at its start tells
    // where a cue begins, also when cues follow each other at once.
    final outlineColor = strong ? context.colors.selection : color;
    final outlineWidth = strong ? 2.0 : 0.0;
    final text = context.theme.textTheme.bodyMedium?.copyWith(
      fontSize: 13,
      fontVariations: const [.weight(600)],
      color: context.colors.contentPrimary,
    );
    final surface = switch (data.element) {
      TimelineSegment() => TimelineSegmentSurface(
        data: data,
        fillColor: Color.alphaBlend(
          color.withValues(alpha: data.isPreview ? 0.34 : 0.22),
          ground,
        ),
        outlineColor: outlineColor,
        outlineWidth: outlineWidth,
        child: Row(
          children: [
            Container(
              width: 4,
              margin: const EdgeInsetsDirectional.fromSTEB(4, 5, 0, 5),
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsetsDirectional.only(start: 8, end: 6),
                child: Text(
                  label,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                  style: text,
                ),
              ),
            ),
          ],
        ),
      ),
      TimelineKeyframe() => TimelineKeyframeSurface(
        data: data,
        fillColor: color,
        outlineColor: outlineColor,
        outlineWidth: outlineWidth,
        child: const SizedBox.expand(),
      ),
    };
    // The cue reads as its label alone whatever its surface draws inside;
    // the plane gives every element its own node, so the label merges into
    // the cue's focus node when it is selectable.
    return Semantics(
      label: label,
      child: ExcludeSemantics(child: surface),
    );
  }
}

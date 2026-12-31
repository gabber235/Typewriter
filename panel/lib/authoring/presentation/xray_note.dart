import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// What the X-ray says under a card in the fewest words: what it is to the
/// player and since when, or what it came to and how long ago.
///
/// It stands on the [GraphFilm], so its words are white. A screen reader hears
/// the same from the card.
class XRayNote extends StatelessWidget {
  const XRayNote({
    required this.state,
    required this.visits,
    required this.nameOf,
    required this.pageOf,
    required this.onGo,
    required this.onClear,
    required this.onReplay,
    super.key,
  });

  /// More newer paths than this, and only the beginning of a path has its age.
  static const _spoken = 3;

  final XRayState? state;

  /// The newest first.
  final List<XRayVisit> visits;

  /// What an entry is called, on this page or elsewhere.
  final String? Function(skir.ResourceId entry) nameOf;

  /// What the page is called that an entry elsewhere is on.
  final String? Function(skir.ResourceId entry) pageOf;

  /// Goes to an entry on another page.
  final ValueChanged<skir.ResourceId> onGo;

  /// Clears paths that begin here.
  final ValueChanged<Iterable<XRayTrigger>> onClear;

  /// Looks back at the newest path that begins here.
  final ValueChanged<XRayTrigger> onReplay;

  /// The note of an entry, or null where there is nothing to say.
  static bool speaks(XRayState? state, List<XRayVisit> visits) =>
      (state?.holds ?? false) ||
      visits.any((it) => it.rank < _spoken || it.first || it.moment.failed);

  @override
  Widget build(BuildContext context) {
    final state = this.state?.holds ?? false ? this.state : null;
    final visit = visits.firstOrNull;
    final fresh = state != null ? 1.0 : GraphTrail.freshOf(visit?.rank ?? 0);
    final ink = Color.lerp(
      FilmColors.faint,
      FilmColors.bone,
      0.5 + 0.5 * fresh,
    )!;
    final style = context.theme.textTheme.bodySmall!.copyWith(
      fontSize: 12,
      height: 1.3,
      color: ink,
    );
    final failed = state == null && (visit?.moment.failed ?? false);
    final quiet = style.copyWith(
      color: failed ? FilmColors.brokenWords : ink.withValues(alpha: 0.8),
    );
    final begins = [
      for (final visit in visits)
        if (visit.first) visit.path.trigger,
    ];
    // The run may have begun on another page.
    final began = {
      for (final trigger in begins) nameOf(trigger.entry) ?? "this card",
    }.join(" and ");
    final shown = state?.told ?? visit?.moment.told;
    return _Lines(
      children: [
        if (shown != null)
          ExcludeSemantics(
            child: Text(
              shown,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              // The film below lies as wide as the words, not as the card.
              textWidthBasis: TextWidthBasis.longestLine,
              style: style,
            ),
          ),
        Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 5,
          children: [
            XRaySign(
              failed
                  ? XRayMeaning.failed
                  : state != null
                  ? XRayMeaning.now
                  : XRayMeaning.happened,
              color: failed ? FilmColors.broken : ink,
            ),
            Flexible(
              child: ExcludeSemantics(
                child: RepaintBoundary(
                  child: Aging(
                    state?.said ?? visit!.said,
                    since: state == null ? visit!.moment.last : state.since,
                    style: quiet,
                  ),
                ),
              ),
            ),
          ],
        ),
        // On a row of its own, so there is room for both at every size.
        if (begins.isNotEmpty)
          Wrap(
            // The first throws the run away, so no finger may take it for the
            // other one.
            spacing: _Act.byFinger(context) ? context.spacing.space3 : 2,
            children: [
              _Act(
                "Clear",
                label: "Clear what began at $began",
                style: style,
                onPressed: () => onClear(begins),
              ),
              _Act(
                "Replay",
                label:
                    "Replay what began at "
                    "${nameOf(begins.first.entry) ?? "this card"}",
                icon: Icons.replay_rounded,
                style: style,
                onPressed: () => onReplay(begins.first),
              ),
            ],
          ),
        for (final (entries, words, icon) in [
          (visit?.before, "From", Icons.arrow_back_rounded),
          (visit?.after, "On to", Icons.arrow_forward_rounded),
        ])
          for (final MapEntry(key: page, value: entry) in {
            for (final entry in entries ?? const <skir.ResourceId>[])
              ?pageOf(entry): entry,
          }.entries)
            _Act(
              "$words $page",
              icon: icon,
              style: style,
              onPressed: () => onGo(entry),
            ),
      ],
    );
  }
}

/// The lines of a note, one below the other, on one patch of film. What lies
/// under the words, such as a sheet that somebody wrote on, then does not run
/// through them. The patch follows the ends of the lines in one smooth curve and
/// fades out, so it has no edge that looks like a card.
class _Lines extends Flex {
  const _Lines({required super.children})
    : super(
        direction: Axis.vertical,
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
      );

  @override
  RenderFlex createRenderObject(BuildContext context) => _RenderLines(
    direction: direction,
    crossAxisAlignment: crossAxisAlignment,
    mainAxisSize: mainAxisSize,
    textDirection: getEffectiveTextDirection(context),
    around: _aroundIn(context),
  );

  @override
  void updateRenderObject(BuildContext context, _RenderLines renderObject) {
    super.updateRenderObject(context, renderObject);
    renderObject.around = _aroundIn(context);
  }

  static EdgeInsets _aroundIn(BuildContext context) {
    final spacing = context.spacing;
    return EdgeInsets.fromLTRB(
      spacing.space3,
      3,
      spacing.space3,
      spacing.space2,
    );
  }
}

class _RenderLines extends RenderFlex {
  _RenderLines({
    required super.direction,
    required super.crossAxisAlignment,
    required super.mainAxisSize,
    required super.textDirection,
    required this._around,
  });

  /// How far the film goes on around the words.
  EdgeInsets get around => _around;
  EdgeInsets _around;
  set around(EdgeInsets around) {
    if (around == _around) return;
    _around = around;
    markNeedsPaint();
  }

  /// How softly the film ends.
  static const _soft = 6.0;

  /// How fast the film rounds off from the end of a long line to a short one.
  static const _bend = 0.1;

  @override
  void paint(PaintingContext context, Offset offset) {
    final lines = <Rect>[];
    for (var line = firstChild; line != null; line = childAfter(line)) {
      final at = (line.parentData! as FlexParentData).offset + offset;
      if (!line.size.isEmpty) lines.add(_around.inflateRect(at & line.size));
    }
    if (lines.isNotEmpty) {
      context.canvas.drawPath(
        _shapeOf(lines),
        Paint()
          ..color = FilmColors.plate
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, _soft),
      );
    }
    super.paint(context, offset);
  }

  /// One shape around all of [lines].
  static Path _shapeOf(List<Rect> lines) {
    double away(Rect line, double y) {
      final beyond = max(0, max(line.top - y, y - line.bottom));
      return _bend * beyond * beyond;
    }

    final heights = [
      for (var y = lines.first.top; y < lines.last.bottom; y += 2) y,
      lines.last.bottom,
    ];
    return Path()..addPolygon([
      for (final y in heights)
        Offset(lines.map((line) => line.right - away(line, y)).max, y),
      for (final y in heights.reversed)
        Offset(lines.map((line) => line.left + away(line, y)).min, y),
    ], true);
  }
}

/// Something to press between the words of a note.
class _Act extends StatelessWidget {
  const _Act(
    this.words, {
    required this.style,
    required this.onPressed,
    this.label,
    this.icon,
  });

  final String words;
  final String? label;
  final IconData? icon;
  final TextStyle style;
  final VoidCallback onPressed;

  /// Whether a finger presses it, also in the narrow window of a phone that a
  /// person tries out on a desktop.
  static bool byFinger(BuildContext context) => usesTouch || context.isMobile;

  @override
  Widget build(BuildContext context) => Pressable(
    label: label ?? words,
    radius: 6,
    color: FilmColors.bone,
    onPressed: onPressed,
    child: ConstrainedBox(
      constraints: byFinger(context)
          ? const BoxConstraints(minWidth: 44, minHeight: 44)
          : const BoxConstraints(),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: context.spacing.space1,
          children: [
            if (icon case final icon?) Icon(icon, size: 13),
            Flexible(
              child: Text(
                words,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style.strong.copyWith(color: FilmColors.bone),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

enum XRayMeaning { now, happened, failed }

/// A small sign for what a light of the X-ray means: full for what is so now, a
/// ring for what happened, and a cross for what went wrong.
class XRaySign extends StatelessWidget {
  const XRaySign(this.meaning, {required this.color, super.key});

  final XRayMeaning meaning;
  final Color color;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: const Size.square(9),
    painter: _SignPainter(meaning, color),
  );
}

class _SignPainter extends CustomPainter {
  const _SignPainter(this.meaning, this.color);

  final XRayMeaning meaning;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final middle = size.center(Offset.zero);
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.6;
    switch (meaning) {
      case XRayMeaning.now:
        canvas.drawCircle(middle, size.width / 2, Paint()..color = color);
      case XRayMeaning.happened:
        canvas.drawCircle(middle, size.width / 2 - 0.8, line);
      case XRayMeaning.failed:
        final area = (Offset.zero & size).deflate(1.4);
        canvas
          ..drawLine(area.topLeft, area.bottomRight, line)
          ..drawLine(area.topRight, area.bottomLeft, line);
    }
  }

  @override
  bool shouldRepaint(_SignPainter old) =>
      old.meaning != meaning || old.color != color;
}

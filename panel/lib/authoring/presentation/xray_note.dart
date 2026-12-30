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
    required this.name,
    required this.state,
    required this.visits,
    required this.pageOf,
    required this.onGo,
    required this.onClear,
    required this.onReplay,
    super.key,
  });

  /// More newer paths than this, and only the beginning of a path has its age.
  static const _spoken = 3;

  /// What the entry is called.
  final String? name;
  final XRayState? state;

  /// The newest first.
  final List<XRayVisit> visits;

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
    final shown = state?.told ?? visit?.moment.told;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (shown != null)
          ExcludeSemantics(
            child: Text(
              shown,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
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
            if (begins.isNotEmpty) ...[
              _Act(
                "Clear",
                label: "Clear what began at ${name ?? "this card"}",
                style: style,
                onPressed: () => onClear(begins),
              ),
              _Act(
                "Replay",
                label: "Replay what began at ${name ?? "this card"}",
                icon: Icons.replay_rounded,
                style: style,
                onPressed: () => onReplay(begins.first),
              ),
            ],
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

  @override
  Widget build(BuildContext context) => Pressable(
    label: label ?? words,
    radius: 6,
    color: FilmColors.bone,
    onPressed: onPressed,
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

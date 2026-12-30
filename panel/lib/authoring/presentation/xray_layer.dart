import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// Tells on a card all that the X-ray knows about it, while a person points at
/// it and to a screen reader: whether it is so for the player now, or why not,
/// and every path that came by. Without an [xray] it is only [child].
class XRayLayer extends StatelessWidget {
  const XRayLayer({
    required this.xray,
    required this.entry,
    required this.nameOf,
    required this.child,
    this.problems = const [],
    super.key,
  });

  final PageXRay? xray;
  final skir.ResourceId entry;

  /// What an entry is called.
  final String? Function(skir.ResourceId entry) nameOf;

  /// What is wrong with the entry, which its own tip tells otherwise.
  final List<PortablePresentationDiagnostic> problems;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final xray = this.xray;
    final state = xray?.states[entry];
    final visits = xray?.visitsOf(entry) ?? const [];
    final knows = state != null || visits.isNotEmpty;
    final spoken = !knows
        ? null
        : [
            if (state != null)
              [
                "${state.holds ? "True" : "Not true"} for ${xray!.player} now",
                ?state.told,
              ].join(". "),
            for (final visit in visits.take(1))
              [
                "${visit.moment.failed ? "Went wrong" : "Happened"} at "
                    "${TimeOfDay.fromDateTime(visit.moment.last.toLocal()).format(context)}",
                ?visit.moment.told,
              ].join(". "),
          ].join(". ");
    return Semantics(
      value: spoken,
      child: Tooltip(
        message: spoken ?? "",
        excludeFromSemantics: true,
        look: TooltipLook(
          card: const PointingCardLook(fill: FilmColors.card),
          padding: EdgeInsets.symmetric(
            horizontal: context.spacing.space4,
            vertical: context.spacing.space3,
          ),
        ),
        words: knows
            ? XRayStory(
                name: nameOf(entry),
                player: xray!.player,
                state: state,
                visits: visits,
                nameOf: nameOf,
                problems: problems,
              )
            : null,
        child: TooltipVisibility(visible: !knows, child: child),
      ),
    );
  }
}

/// All that is known about one entry and the player.
class XRayStory extends StatelessWidget {
  const XRayStory({
    required this.name,
    required this.player,
    required this.state,
    required this.visits,
    required this.nameOf,
    this.problems = const [],
    super.key,
  });

  final String? name;
  final String player;
  final XRayState? state;
  final List<XRayVisit> visits;
  final String? Function(skir.ResourceId entry) nameOf;
  final List<PortablePresentationDiagnostic> problems;

  /// So many older paths are told apart. The rest is a number.
  static const _others = 2;

  @override
  Widget build(BuildContext context) {
    final text = context.theme.textTheme;
    final quiet = text.bodySmall!.copyWith(
      color: FilmColors.bone.withValues(alpha: 0.75),
      height: 1.4,
    );
    final plain = text.bodyMedium!.copyWith(
      color: FilmColors.bone,
      height: 1.35,
    );
    final visit = visits.firstOrNull;
    final others = visits.skip(1);
    final gave = {...?visit?.moment.gave, ...?state?.gave};
    return Surface(
      color: FilmColors.card,
      foreground: FilmColors.bone,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        spacing: context.spacing.space2,
        children: [
          if (name case final name?)
            Text(name, style: text.titleSmall!.copyWith(color: plain.color)),
          if (state case final state?)
            _Fact(
              sign: state.holds ? XRayMeaning.now : null,
              head: Aging(
                (now) =>
                    state.holds ? state.said(now) : "Not true for $player now",
                since: state.holds ? state.since : null,
                style: plain.strong,
              ),
              told: [if (state.told case final told?) Text(told, style: plain)],
            ),
          if (visit case final visit?)
            _Fact(
              sign: visit.moment.failed
                  ? XRayMeaning.failed
                  : XRayMeaning.happened,
              head: Aging(
                visit.told,
                since: visit.moment.last,
                style: plain.strong,
              ),
              told: [
                for (final cause in visit.causes)
                  if (nameOf(cause.entry) case final from?)
                    Text(
                      visit.moment.at.difference(cause.last).after(from),
                      style: quiet,
                    ),
                if (visit.moment.told case final told? when told != state?.told)
                  Text(told, style: plain),
              ],
            ),
          if (gave.isNotEmpty)
            Table(
              defaultColumnWidth: const IntrinsicColumnWidth(),
              children: [
                for (final MapEntry(key: part, value: gave) in gave.entries)
                  TableRow(
                    children: [
                      Padding(
                        padding: EdgeInsetsDirectional.only(
                          end: context.spacing.space4,
                        ),
                        child: FormulaWords("`$part`", style: quiet),
                      ),
                      Text(
                        gave,
                        style: quiet.technical.copyWith(color: plain.color),
                      ),
                    ],
                  ),
              ],
            ),
          for (final other in others.take(_others))
            Aging(
              (now) =>
                  "Also ${now.difference(other.moment.last).ago}, from "
                  "${nameOf(other.path.trigger.entry) ?? "another page"}",
              since: other.moment.last,
              style: quiet,
            ),
          if (others.length > _others)
            Text("And ${others.length - _others} more", style: quiet),
          for (final (message, severe) in problems.told)
            ProblemLine(message, severe: severe, style: plain),
        ],
      ),
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact({required this.sign, required this.head, required this.told});

  final XRayMeaning? sign;
  final Widget head;
  final List<Widget> told;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Row(
        mainAxisSize: MainAxisSize.min,
        spacing: context.spacing.space2,
        children: [
          if (sign case final sign?)
            XRaySign(
              sign,
              color: sign == XRayMeaning.failed
                  ? FilmColors.broken
                  : FilmColors.bone,
            ),
          Flexible(child: head),
        ],
      ),
      ...told,
    ],
  );
}

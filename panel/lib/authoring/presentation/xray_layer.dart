import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// Tells on a card all that the X-ray knows about it, while a person points at
/// it and to a screen reader: whether it is so for the player now, or why not,
/// and every path that came by. Without an [xray] it is only [child].
class XRayLayer extends StatelessWidget {
  const XRayLayer({
    required this.scope,
    required this.xray,
    required this.entry,
    required this.nameOf,
    required this.child,
    this.problems = const [],
    super.key,
  });

  final AuthoringScope scope;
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
            ? Consumer(
                builder: (context, ref, _) => switch (ref
                    .watch(workingAuthoringDocumentProvider(scope))
                    .value) {
                  final document? => XRayStory(
                    document: document,
                    entry: entry,
                    player: xray!.player,
                    state: state,
                    visits: visits,
                    nameOf: nameOf,
                    problems: problems,
                  ),
                  null => const SizedBox.shrink(),
                },
              )
            : null,
        child: TooltipVisibility(visible: !knows, child: child),
      ),
    );
  }
}

/// All that is known about one entry and the player, as the types of the entry
/// say it. The panel fills in what it knows and draws what a light means, which
/// is the same for every entry.
class XRayStory extends HookWidget {
  const XRayStory({
    required this.document,
    required this.entry,
    required this.player,
    required this.state,
    required this.visits,
    required this.nameOf,
    this.problems = const [],
    super.key,
  });

  final AuthoringDocument document;
  final skir.ResourceId entry;
  final String player;
  final XRayState? state;
  final List<XRayVisit> visits;
  final String? Function(skir.ResourceId entry) nameOf;
  final List<PortablePresentationDiagnostic> problems;

  @override
  Widget build(BuildContext context) {
    final now = clock.now();
    useRefreshAt(_nextChange(now), now: clock.now);
    final record = document.resource(entry);
    final selection = record == null
        ? null
        : document.catalog.selectPresentation(
            record.configuration,
            skir.PresentationRole.xray,
          );
    final material = switch (selection) {
      SelectedEditorPresentation(:final material) => material,
      _ => null,
    };
    final host = useMemoized(
      () => material == null
          ? null
          : AuthoredPresentationHost(
              resource: entry,
              source: document,
              material: material,
              role: skir.PresentationRole.xray,
              budget: skir.EvaluationBudget(
                maxSteps: 10000,
                maxCollectionItems: 1000,
              ),
              capabilities: const PortablePresentationCapabilities(),
              readOnly: true,
              // This card tells them itself, in words.
              issues: const ResourceIssues(),
            ),
      [document, entry, material],
    );
    useEffect(() => host?.dispose, [host]);
    final text = context.theme.textTheme;
    return Surface(
      color: FilmColors.card,
      foreground: FilmColors.bone,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        spacing: context.spacing.space2,
        children: [
          if (host != null)
            PortablePresentationRenderer(
              key: ObjectKey(host),
              host: host,
              contextBindings: {
                xraySightBindingId: _sight.toExpressionBinding(),
                xrayStoryBindingId: _told(now).toExpressionBinding(),
              },
              contentBuilder: (node, scope) => PortablePresentationNodeRenderer(
                node: node,
                scope: scope.withSlotBuilders({
                  "xray.sign.now": (_) => _sign(
                    context,
                    state?.holds ?? false ? XRayMeaning.now : null,
                  ),
                  "xray.sign.happened": (_) => _sign(
                    context,
                    visits.firstOrNull?.moment.failed ?? false
                        ? XRayMeaning.failed
                        : XRayMeaning.happened,
                  ),
                  "xray.gave": (_) => _gave(context),
                }),
              ),
            ),
          for (final (message, severe) in problems.told)
            ProblemLine(
              message,
              severe: severe,
              style: text.bodyMedium!.copyWith(
                color: FilmColors.bone,
                height: 1.35,
              ),
            ),
        ],
      ),
    );
  }

  static Widget _sign(BuildContext context, XRayMeaning? meaning) =>
      meaning == null
      ? const SizedBox.shrink()
      : Padding(
          padding: EdgeInsetsDirectional.only(end: context.spacing.space2),
          child: XRaySign(
            meaning,
            color: meaning == XRayMeaning.failed
                ? FilmColors.broken
                : FilmColors.bone,
          ),
        );

  /// What it was given, with names as a formula has them.
  Widget _gave(BuildContext context) {
    final gave = {...?visits.firstOrNull?.moment.gave, ...?state?.gave};
    if (gave.isEmpty) return const SizedBox.shrink();
    final style = context.theme.textTheme.bodySmall!.copyWith(
      color: FilmColors.bone,
      height: 1.4,
    );
    return Padding(
      padding: EdgeInsets.only(top: context.spacing.space2),
      child: Table(
        defaultColumnWidth: const IntrinsicColumnWidth(),
        children: [
          for (final MapEntry(key: name, :value) in gave.entries)
            TableRow(
              children: [
                Padding(
                  padding: EdgeInsetsDirectional.only(
                    end: context.spacing.space4,
                  ),
                  child: FormulaWords("`$name`", style: style),
                ),
                Text(value, style: style.technical),
              ],
            ),
        ],
      ),
    );
  }

  /// When the first of the words about time are no longer true.
  DateTime _nextChange(DateTime now) =>
      [
        if (state case XRayState(holds: true, :final since?)) since,
        for (final visit in visits.take(1 + _others)) visit.moment.last,
      ].map((since) => now.add(now.difference(since).untilNext)).minOrNull ??
      now;

  /// What the card is about first: what is so now, or else what happened.
  skir.XRaySight get _sight {
    final moment = state == null ? visits.firstOrNull?.moment : null;
    return skir.XRaySight(
      player: player,
      event: moment?.event ?? "",
      failed: moment?.failed ?? false,
      outcome: state?.told ?? moment?.told ?? "",
    );
  }

  /// So many older paths are told apart. The rest is a number.
  static const _others = 2;

  skir.XRayStory _told(DateTime now) {
    final state = this.state;
    final visit = visits.firstOrNull;
    final others = visits.skip(1);
    final holds = state?.holds ?? false;
    final happened = visit?.moment.told ?? "";
    return skir.XRayStory(
      name: switch (document.resource(entry)) {
        final record? => document.catalog.appearanceOf(record).name,
        null => "",
      },
      now: skir.XRayNow(
        known: state != null,
        holds: holds,
        when: state == null
            ? ""
            : holds
            ? state.said(now)
            : "Not true for $player now",
        words: state?.told ?? "",
      ),
      happened: skir.XRayHappened(
        known: visit != null,
        failed: visit?.moment.failed ?? false,
        when: visit?.told(now) ?? "",
        // The same words twice tell nothing more.
        words: happened == state?.told ? "" : happened,
        causes: [
          for (final cause in visit?.causes ?? const <XRayMoment>[])
            if (nameOf(cause.entry) case final from?)
              visit!.moment.at.difference(cause.last).after(from),
        ],
      ),
      others: [
        for (final other in others.take(_others))
          "Also ${now.difference(other.moment.last).ago}, from "
              "${nameOf(other.path.trigger.entry) ?? "another page"}",
        if (others.length > _others) "And ${others.length - _others} more",
      ],
    );
  }
}

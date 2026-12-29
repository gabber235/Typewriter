import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// A resource on a graph: its [ResourceMark], its name, and under that the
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
    this.flow = ResourceFlow.goesOn,
    this.exits = const {},
    this.problems = const [],
    super.key,
  });

  final skir.ResourceAppearance appearance;
  final String kind;
  final String? fact;
  final ResourceFlow flow;

  /// Its exits by name, each with how far along its side it is, from 0 to 1. A
  /// card with room for them names them where their lines leave.
  final Map<String, double> exits;

  /// The height from which there is room for more than a name and a fact.
  static const roomy = 84.0;

  /// What is wrong with it.
  final List<PortablePresentationDiagnostic> problems;

  /// What every card stands out with from the canvas.
  static Color groundOf(BuildContext context) => context.isDarkMode
      ? context.colors.surfaceRaised
      : context.colors.surface;

  static const _corners = BorderRadius.all(Radius.circular(10));

  @override
  Widget build(BuildContext context) {
    final interaction = PresentationInteractionScope.of(context);
    final colors = context.colors;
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
      label: appearance.name,
      hint: [
        fact ?? kind,
        ?problemWords(problems)?.withoutCodeMarks,
      ].join(". "),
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
                _content(context, constraints.biggest),
          ),
        ),
      ),
    );
  }

  Widget _content(BuildContext context, Size size) {
    final colors = context.colors;
    final text = context.theme.textTheme;
    final tall = size.height >= roomy;
    final tile = min(min(size.width, size.height) - 14, 34).toDouble();
    final icon = ResourceMark(
      appearance: appearance,
      kind: kind,
      flow: flow,
      ground: groundOf(context),
      size: tile,
    );
    if (size.width < 96) {
      return _told(whole: false, child: Center(child: icon));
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
    final room =
        size.width -
        28 -
        tile -
        (problems.isEmpty ? 0 : 28) -
        (tall && exits.isNotEmpty ? 74 : 0);
    final measured = TextPainter(
      text: TextSpan(text: appearance.name, style: nameStyle),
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
    final name = appearance.name.shortened((shown) {
      final words = TextPainter(
        text: TextSpan(text: shown, style: nameStyle),
        textDirection: TextDirection.ltr,
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: long ? 2 : 1,
      )..layout(maxWidth: max(0, room));
      final fits = !words.didExceedMaxLines;
      words.dispose();
      return fits;
    });
    final named = tall && size.width >= 160 ? exits : const <String, double>{};
    final card = Padding(
      padding: EdgeInsetsDirectional.fromSTEB(8, 6, named.isEmpty ? 10 : 84, 6),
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
                      name,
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
          if (problemColor(context, problems) case final color?)
            Icones(
              problems.areSevere
                  ? "material-symbols:error-rounded"
                  : "material-symbols:warning-rounded",
              color: color,
              size: 18,
            ),
        ],
      ),
    );
    return _told(
      whole: name == appearance.name,
      child: named.isEmpty ? card : _withExits(context, card, named, size),
    );
  }

  /// Tells a person who points at it what the card has no room for: its name
  /// when that does not show [whole], and what is wrong with it.
  Widget _told({required bool whole, required Widget child}) {
    final words = [if (!whole) appearance.name, ?problemWords(problems)];
    return words.isEmpty
        ? child
        : Tooltip(message: words.join("\n"), child: child);
  }

  Widget _withExits(
    BuildContext context,
    Widget card,
    Map<String, double> named,
    Size size,
  ) {
    return Stack(
      fit: StackFit.expand,
      children: [
        card,
        for (final MapEntry(key: exit, value: at) in named.entries)
          PositionedDirectional(
            end: 12,
            top: at * size.height - 10,
            width: 68,
            height: 20,
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: Text(
                exit,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textScaler: MediaQuery.textScalerOf(context)
                    .clamp(maxScaleFactor: 1.3),
                style: context.theme.textTheme.bodySmall?.copyWith(
                  fontSize: 12,
                  height: 1.2,
                  fontVariations: const [.weight(600)],
                  color: context.colors.contentSecondary,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

extension on List<PortablePresentationDiagnostic> {
  bool get areSevere =>
      any((it) => it.severity == skir.DiagnosticSeverity.error);
}

/// The color that calls for a look at [problems], or null without any.
Color? problemColor(
  BuildContext context,
  List<PortablePresentationDiagnostic> problems,
) => switch (problems) {
  [] => null,
  _ when problems.areSevere => context.colors.contentDanger,
  _ => context.colors.contentWarning,
};

/// What [problems] say, each once, or null without any.
String? problemWords(List<PortablePresentationDiagnostic> problems) =>
    {for (final problem in problems) problem.message}.join("\n").nullIfEmpty;

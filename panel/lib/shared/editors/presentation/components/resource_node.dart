import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// A resource on a graph: its [ResourceMark], its name, and under that the
/// one [fact] that tells what it does, or its [kind] while there is none. One
/// that is not [named] yet shows its [kind], softer, where the name comes.
///
/// Its color tells its kind and its outline the part it plays: round is where a
/// chain begins, and pointed is where one of several ways is chosen. Its state
/// comes from the nearest [PresentationInteractionScope].
class ResourceNode extends StatelessWidget {
  const ResourceNode({
    required this.appearance,
    required this.kind,
    this.named = true,
    this.fact,
    this.flow = ResourceFlow.goesOn,
    this.problems = const [],
    super.key,
  });

  final skir.ResourceAppearance appearance;
  final String kind;

  /// Whether [appearance] carries a name a person gave.
  final bool named;
  final String? fact;
  final ResourceFlow flow;

  /// The height from which there is room for more than a name and a fact.
  static const roomy = 84.0;

  /// What is wrong with it.
  final List<PortablePresentationDiagnostic> problems;

  /// The same card with as little as it keeps when it is too far away to read.
  static GraphSketch sketchOf(
    BuildContext context,
    skir.ResourceAppearance appearance, {
    required ResourceFlow flow,
    Color? mark,
  }) {
    final look = AccentGround.of(context, appearance.accentColor);
    return GraphSketch(
      label: appearance.name,
      ground: look.ground,
      ink: look.content,
      shape: ResourceCardShape(flow),
      labelAt: const Offset(_textAt, 18),
      labelSize: 13,
      mark: mark,
    );
  }

  static const _textAt = 50.0;

  String get _title => named ? appearance.name : kind;

  /// The line under the title, which never repeats it.
  String? get _detail => fact ?? (named ? kind : null);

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
    final look = AccentGround.of(context, appearance.accentColor);
    final shape = ResourceCardShape(flow);
    return Semantics(
      label: _title,
      hint: [?_detail, ?problemWords(problems)?.withoutCodeMarks].join(". "),
      excludeSemantics: true,
      child: _Signed(
        severe: problems.isEmpty ? null : problems.areSevere,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOut,
          decoration: ShapeDecoration(
            color: look.ground,
            shape: shape,
            shadows: [
              BoxShadow(
                color: colors.shadow.withValues(alpha: raised ? 0.16 : 0.08),
                blurRadius: raised ? 14 : 6,
                offset: Offset(0, raised ? 4 : 1.5),
              ),
            ],
          ),
          foregroundDecoration: ShapeDecoration(
            shape: shape.copyWith(
              side: BorderSide(
                color: ring ?? colors.selection.withValues(alpha: 0),
                width: 2.5,
                strokeAlign: BorderSide.strokeAlignOutside,
              ),
            ),
          ),
          child: ClipPath(
            clipper: ShapeBorderClipper(shape: shape),
            child: Shine(
              active: !interaction.disabled,
              color: look.content.withValues(alpha: 0.2),
              child: LayoutBuilder(
                builder: (context, constraints) =>
                    _content(context, constraints.biggest, look),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _content(BuildContext context, Size size, AccentGround look) {
    final text = context.theme.textTheme;
    final scaler = MediaQuery.textScalerOf(context);
    final tall = size.height >= roomy;
    // A low row keeps the name and gives up the room around it.
    final low = size.height < 40;
    final icon = ResourceMark(
      appearance: appearance,
      kind: kind,
      color: look.content,
      size: min(
        min(size.width, size.height) - (low ? 6 : 16),
        tall ? 32 : 25,
      ).toDouble(),
    );
    if (size.width < 96) {
      return _told(whole: false, child: Center(child: icon));
    }
    final nameSize = tall
        ? 15.0
        : low
        ? 12.0
        : 13.0;
    final factSize = tall ? 13.0 : 12.0;
    final nameStyle = text.bodyMedium?.copyWith(
      fontSize: nameSize,
      height: 1.25,
      fontVariations: [.weight(named ? 650 : 400)],
      color: named ? look.content : look.contentSecondary,
    );
    final factStyle = text.bodySmall?.copyWith(
      fontSize: factSize,
      height: 1.3,
      color: look.contentSecondary,
    );
    final nameLine = scaler.scale(nameSize) * 1.25;
    final factLine = scaler.scale(factSize) * 1.3;
    final height =
        size.height -
        (tall
            ? 20
            : low
            ? 2
            : 11);
    final before = tall ? 58.0 : _textAt;
    final room =
        size.width - before - 10 - (flow == ResourceFlow.chooses ? 6 : 0);
    int linesOf(String words, TextStyle? style, int most) {
      final painter = TextPainter(
        text: TextSpan(text: words, style: style),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
        maxLines: most,
      )..layout(maxWidth: max(0, room));
      final lines = painter.didExceedMaxLines
          ? most + 1
          : painter.computeLineMetrics().length;
      painter.dispose();
      return lines;
    }

    // Enlarged text keeps the name whole in height and leaves the rest out.
    final most = (height / nameLine + 0.02).floor().clamp(1, tall ? 3 : 2);
    final detail = _detail;
    final name = _title.shortened(
      (shown) => linesOf(shown, nameStyle, most) <= most,
    );
    final lines = min(linesOf(name, nameStyle, most), most);
    final factLines = low
        ? 0
        : ((height - lines * nameLine) / factLine + 0.02).floor();
    final card = Padding(
      padding: EdgeInsetsDirectional.fromSTEB(
        0,
        tall
            ? 10
            : low
            ? 1
            : 6,
        flow == ResourceFlow.chooses ? 16 : 10,
        tall
            ? 10
            : low
            ? 1
            : 5,
      ),
      child: Row(
        crossAxisAlignment: tall
            ? CrossAxisAlignment.start
            : CrossAxisAlignment.center,
        children: [
          SizedBox(
            width: before,
            child: Center(child: icon),
          ),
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
                      maxLines: most,
                      overflow: TextOverflow.ellipsis,
                      style: nameStyle,
                    ),
                    if (detail != null && factLines > 0)
                      Text(
                        detail,
                        maxLines: factLines,
                        overflow: TextOverflow.ellipsis,
                        style: factStyle,
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
    return _told(
      whole: name == _title,
      child: Stack(
        fit: StackFit.expand,
        children: [
          _Ghost(appearance: appearance, color: look.ghost),
          card,
        ],
      ),
    );
  }

  /// Tells a person who points at it what the card has no room for: its name
  /// when that does not show [whole], and what is wrong with it.
  Widget _told({required bool whole, required Widget child}) {
    final title = whole ? null : _title;
    return problems.isEmpty && title == null
        ? child
        : ProblemTip(problems: problems, title: title, child: child);
  }
}

/// A card with a [ProblemSign] on its corner, or without one while [severe] is
/// null. It sticks out of the card, so it breaks the outline of the only ones
/// that need a look. The far away sketch has the same sign at the same place.
class _Signed extends StatelessWidget {
  const _Signed({required this.severe, required this.child});

  final bool? severe;
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    fit: StackFit.passthrough,
    children: [
      child,
      Positioned(
        top: GraphSketch.markAt.dy - GraphSketch.markRadius,
        right: -GraphSketch.markAt.dx - GraphSketch.markRadius,
        child: IgnorePointer(
          child: AnimatedSwitcher(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 260),
            switchInCurve: Curves.easeOutBack,
            switchOutCurve: Curves.easeIn,
            transitionBuilder: (child, shown) =>
                ScaleTransition(scale: shown, child: child),
            child: switch (severe) {
              null => const SizedBox.square(
                dimension: GraphSketch.markRadius * 2,
              ),
              final severe => ProblemSign(
                key: ValueKey(severe),
                severe: severe,
                size: GraphSketch.markRadius * 2,
              ),
            },
          ),
        ),
      ),
    ],
  );
}

/// The icon of a card once more, large and faint, cut off by its edge.
class _Ghost extends StatelessWidget {
  const _Ghost({required this.appearance, required this.color});

  final skir.ResourceAppearance appearance;
  final Color color;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, room) {
      final size = min(room.maxHeight * 1.5, 150.0);
      return OverflowBox(
        alignment: Alignment.bottomRight,
        minWidth: 0,
        minHeight: 0,
        maxWidth: size,
        maxHeight: size,
        child: Transform.translate(
          offset: Offset(size * 0.1, size * 0.2),
          child: Transform.rotate(
            angle: -0.2,
            child: ResourceIcon(
              icon: appearance.icon,
              color: color,
              size: size,
              standIn: const SizedBox.shrink(),
            ),
          ),
        ),
      );
    },
  );
}

/// The color of the [ProblemSign] for [problems], or null without any.
Color? problemColor(List<PortablePresentationDiagnostic> problems) =>
    problems.isEmpty ? null : ProblemSign.colorOf(severe: problems.areSevere);

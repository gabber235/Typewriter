import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// A resource on a graph: its [ResourceMark], its name, and under that the
/// [summary] its type tells. One that is not [named] yet shows its kind, softer,
/// where the name comes.
///
/// Its color tells its kind and its outline the part it plays: round is where a
/// chain begins, and pointed is where one of several ways is chosen. Its state
/// comes from the nearest [PresentationInteractionScope].
class ResourceNode extends StatelessWidget {
  const ResourceNode({
    required this.appearance,
    this.named = true,
    this.summary,
    this.flow = ResourceFlow.goesOn,
    this.problems = const [],
    super.key,
  });

  final skir.ResourceAppearance appearance;

  /// Whether [appearance] carries a name a person gave.
  final bool named;

  /// The one line that tells what it does. Null for a type that has none.
  final String? summary;
  final ResourceFlow flow;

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
      shape: PresentationOutline(flow: flow),
      labelAt: const Offset(50, 18),
      labelSize: 13,
      mark: mark,
    );
  }

  String get _title => named ? appearance.name : appearance.kind;

  @override
  Widget build(BuildContext context) {
    final outline = PresentationOutline(flow: flow);
    return Semantics(
      label: _title,
      hint: [
        if (summary != _title) ?summary,
        ?problemWords(problems)?.withoutCodeMarks,
      ].join(". "),
      excludeSemantics: true,
      child: ResourceCardFrame(
        outline: outline,
        ink: AccentGround.of(context, appearance.accentColor).content,
        problems: problems,
        child: ResourceGround(
          appearance: appearance,
          outline: outline,
          child: Builder(
            builder: (context) => AdaptiveLeadingLayout(
              gap: ResourceRoom.gap,
              alignment: ResourceRoom.maybeOf(context)!.beside,
              leading: ResourceMark(appearance: appearance),
              center: ResourceLabel(
                title: _title,
                named: named,
                detail: summary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The color of the [ProblemSign] for [problems], or null without any.
Color? problemColor(List<PortablePresentationDiagnostic> problems) =>
    problems.isEmpty ? null : ProblemSign.colorOf(severe: problems.areSevere);

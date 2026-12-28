import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// The handle on one link of a graph: selecting it opens the link in the
/// inspector, and an entry dropped on it goes between the two ends. It shows
/// whether the link has a condition.
class AuthoredGraphLink extends HookConsumerWidget {
  const AuthoredGraphLink({
    required this.scope,
    required this.location,
    super.key,
  });

  final AuthoringScope scope;

  /// Where the link is stored.
  final skir.ValueLocation location;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final focus = useFocusNode();
    final document = ref.watch(workingAuthoringDocumentProvider(scope)).value;
    final link = document?.storedLink(location);
    if (document == null || link == null) return const SizedBox.shrink();
    return Selector(
      selectableId: AuthoringLinkIdentifier(scope: scope, location: location),
      focusNode: focus,
      builder: (selected, focused, hovered) => ResourceDropTarget.at(
        scope: scope,
        destination: DropDestination.chainLink(location),
        builder: (context, hover) => ResourceDropHighlight(
          hover: hover,
          child: GraphLinkHandle(
            label: document.labelOf(link),
            conditional: link.conditional,
            selected: selected,
            focused: focused,
            hovered: hovered,
          ),
        ),
      ),
    );
  }
}

/// How the handle of a link looks: a dot on its line, or a filter when the link
/// is only possible under a condition.
class GraphLinkHandle extends StatelessWidget {
  const GraphLinkHandle({
    required this.label,
    this.conditional = false,
    this.selected = false,
    this.focused = false,
    this.hovered = false,
    super.key,
  });

  /// What a person reads for the link.
  final String label;
  final bool conditional;
  final bool selected;
  final bool focused;
  final bool hovered;

  static const double _dot = 8;
  static const double _ring = 12;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final color = selected || hovered ? colors.primary : colors.outline;
    return Semantics(
      label: label,
      child: Tooltip(
        message: label,
        excludeFromSemantics: true,
        child: Center(
          child: FocusHighlight(
            type: focused ? FocusType.primaryFocus : FocusType.none,
            borderRadius: BorderRadius.circular(_ring),
            child: conditional || selected || focused || hovered
                ? DecoratedBox(
                    decoration: BoxDecoration(
                      color: selected ? color : colors.surface,
                      border: Border.all(color: color, width: 1.5),
                      shape: BoxShape.circle,
                    ),
                    child: SizedBox.square(
                      dimension: 16,
                      child: conditional
                          ? Icon(
                              Icons.filter_alt,
                              size: 10,
                              color: selected ? colors.onPrimary : color,
                            )
                          : null,
                    ),
                  )
                : DecoratedBox(
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                    ),
                    child: const SizedBox.square(dimension: _dot),
                  ),
          ),
        ),
      ),
    );
  }
}

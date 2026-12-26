import "package:typewriter_panel/typewriter_panel.dart";

/// Shared interactive surface for one search result, as a card or compact row.
///
/// Result widgets supply content and semantic color. The controller owns
/// selection and preview, while Flutter owns keyboard focus. This card combines
/// supplied flags with its InkWell interaction state for descendant portable
/// presentation. Missing callbacks disable the corresponding gestures.
///
/// Selection shows as a stronger fill and focus as an outline, painted over the
/// row so that no state moves its content.
///
/// A row in the command palette also shows the [SearchResultControls] around
/// it, and reacts to the pointer as a whole.
class SearchResultCard extends HookWidget {
  const SearchResultCard({
    required this.color,
    required this.content,
    this.density = SearchResultDensity.row,
    this.prefix,
    this.suffix,
    this.selected = false,
    this.focused = false,
    this.available = true,
    this.onTap,
    this.onLongPress,
    super.key,
  });

  final Color color;
  final SearchResultDensity density;
  final Widget? prefix;
  final Widget content;
  final Widget? suffix;
  final bool selected;
  final bool focused;

  /// Whether the result can be used now. One that cannot loses its color.
  final bool available;

  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final states = useWidgetStatesController();
    final keyboardFocused = useState(false);
    final hovered = useState(false);
    final actionFocused = useState(false);
    final outlined = focused || keyboardFocused.value;
    final inPalette = density == SearchResultDensity.row;
    final controls = inPalette ? SearchResultControls.maybeOf(context) : null;
    // The mark of a row jumps along with the keys, also when they are held.
    final duration = inPalette ? Duration.zero : 180.ms;
    final palette = SearchResultPalette.resolve(
      context,
      accent: color,
      density: density,
      selected: selected,
      focused: outlined,
      available: available,
    );
    final borderRadius = BorderRadius.circular(density.cornerRadius);

    final row = AnimatedContainer(
      duration: duration,
      curve: Curves.easeOutCubic,
      foregroundDecoration: BoxDecoration(
        borderRadius: borderRadius,
        border: outlined
            ? Border.all(
                color: inPalette ? context.colors.focusRing : palette.ink,
                width: 2,
              )
            : null,
      ),
      child: SurfaceContainer(
        duration: duration,
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          color: inPalette && hovered.value
              ? Color.alphaBlend(
                  palette.ink.withValues(alpha: 0.08),
                  palette.fill,
                )
              : palette.fill,
          borderRadius: borderRadius,
        ),
        foregroundFor: (context, displayed) =>
            context.colors.contentPrimary.readableOn(displayed),
        secondaryForeground: palette.secondary,
        child: SearchResultScope(
          palette: palette,
          density: density,
          child: Material(
            color: Colors.transparent,
            borderRadius: borderRadius,
            // Assistive technology reads the stronger fill as the selected
            // state. Dropdown rows also announce the highlighted row that way,
            // because the keyboard focus stays in the query field.
            child: _WithActions(
              controls: controls,
              revealed: outlined || hovered.value || actionFocused.value,
              active: outlined,
              color: palette.secondary,
              child: Semantics(
                container: true,
                button: onTap != null,
                selected: selected || focused,
                child: InkWell(
                  statesController: states,
                  borderRadius: borderRadius,
                  onTap: onTap,
                  onLongPress: onLongPress,
                  onFocusChange: (value) => keyboardFocused.value = value,
                  focusColor: Colors.transparent,
                  hoverColor: inPalette
                      ? Colors.transparent
                      : palette.ink.withValues(alpha: 0.06),
                  splashColor: palette.ink.withValues(alpha: 0.12),
                  highlightColor: Colors.transparent,
                  child: ValueListenableBuilder<Set<WidgetState>>(
                    valueListenable: states,
                    builder: (context, value, _) =>
                        PresentationInteractionScope(
                          value: PresentationInteraction.fromWidgetStates(value)
                              .copyWith(
                                selected: selected,
                                focused:
                                    focused ||
                                    value.contains(WidgetState.focused),
                              ),
                          child: ClipRRect(
                            borderRadius: borderRadius,
                            child: ConstrainedBox(
                              constraints: BoxConstraints(
                                minHeight: density.minHeight,
                              ),
                              child: Padding(
                                padding: EdgeInsetsDirectional.only(
                                  start: density.gap,
                                  end: 14,
                                ),
                                child: Row(
                                  children: [
                                    if (prefix != null) ...[
                                      Padding(
                                        padding: EdgeInsets.symmetric(
                                          vertical: context.spacing.space1,
                                        ),
                                        child: prefix,
                                      ),
                                      SizedBox(width: density.gap),
                                    ],
                                    Expanded(
                                      child: Padding(
                                        padding: EdgeInsets.symmetric(
                                          vertical: density.padding,
                                        ),
                                        child: content,
                                      ),
                                    ),
                                    if (controls?.verb case final verb?) ...[
                                      SizedBox(width: density.gap),
                                      SearchResultVerb(
                                        verb: verb,
                                        active: outlined,
                                        color: palette.secondary,
                                        shortcut: suffix,
                                      ),
                                    ] else if (suffix != null &&
                                        controls == null) ...[
                                      SizedBox(width: density.gap),
                                      ?suffix,
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if (!inPalette) return row;
    return MouseRegion(
      onEnter: (_) => hovered.value = true,
      onExit: (_) => hovered.value = false,
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onFocusChange: (focused) => actionFocused.value = focused,
        child: row,
      ),
    );
  }
}

/// A result with the buttons of its [controls] beside it.
class _WithActions extends StatelessWidget {
  const _WithActions({
    required this.controls,
    required this.revealed,
    required this.active,
    required this.color,
    required this.child,
  });

  final SearchResultControls? controls;
  final bool revealed;
  final bool active;
  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final controls = this.controls;
    if (controls == null) return child;
    return Row(
      children: [
        Expanded(child: child),
        SearchResultActionButtons(
          controls: controls,
          revealed: revealed,
          active: active,
          color: color,
        ),
      ],
    );
  }
}

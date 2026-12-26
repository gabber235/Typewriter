import "package:typewriter_panel/typewriter_panel.dart";

/// Below this width a palette row offers its actions as words only, and a row
/// has no room for the keys that open it.
const searchControlsNarrowWidth = 640.0;

/// Below this width a palette row has no room for its actions.
const searchControlsPhoneWidth = 490.0;

/// Below this width a palette row does not say what opening it does.
const _verbWidth = 380.0;

/// One thing a person can do with a result besides opening it.
final class SearchResultControl {
  const SearchResultControl({
    required this.label,
    required this.onPressed,
    this.icon,
  });

  final String label;
  final String? icon;

  /// Null while it cannot be done.
  final VoidCallback? onPressed;
}

/// Gives a palette row what it can do.
///
/// The palette knows the commands of a result and the renderer knows how the
/// result looks, so the row takes these from the tree around it.
class SearchResultControls extends InheritedWidget {
  const SearchResultControls({
    required this.verb,
    required this.actions,
    required this.onMore,
    required super.child,
    super.key,
  });

  /// What opening the result does, null when it cannot be opened now.
  final String? verb;
  final List<SearchResultControl> actions;

  /// Shows every action, null when there are none.
  final VoidCallback? onMore;

  static SearchResultControls? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SearchResultControls>();

  // The actions hold callbacks, which differ after each build.
  @override
  bool updateShouldNotify(SearchResultControls oldWidget) => true;
}

/// Lets a row list every action of its result, where there is a place for it.
class SearchActionsScope extends InheritedWidget {
  const SearchActionsScope({
    required this.showActions,
    required super.child,
    super.key,
  });

  final ValueChanged<SearchResult> showActions;

  static ValueChanged<SearchResult>? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<SearchActionsScope>()
      ?.showActions;

  @override
  bool updateShouldNotify(SearchActionsScope oldWidget) =>
      showActions != oldWidget.showActions;
}

/// What opening a palette row does, at the end of the row.
class SearchResultVerb extends StatelessWidget {
  const SearchResultVerb({
    required this.verb,
    required this.active,
    required this.color,
    this.shortcut,
    super.key,
  });

  final String verb;
  final bool active;
  final Color color;
  final Widget? shortcut;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    if (width < _verbWidth) return const SizedBox.shrink();
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 6,
      children: [
        // The row itself is the button, so its name is all there is to read.
        ExcludeSemantics(
          child: Text(
            verb,
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: active ? context.colors.contentInfo : color),
          ),
        ),
        if (width >= searchControlsNarrowWidth) ?shortcut,
      ],
    );
  }
}

/// The buttons beside a palette row.
class SearchResultActionButtons extends StatelessWidget {
  const SearchResultActionButtons({
    required this.controls,
    required this.revealed,
    required this.active,
    required this.color,
    super.key,
  });

  final SearchResultControls controls;

  /// Whether the row is active, hovered or focused, and so shows its actions.
  final bool revealed;
  final bool active;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final named = active && width < searchControlsPhoneWidth;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (revealed && width >= searchControlsPhoneWidth)
          for (final action in controls.actions.take(2))
            _ActionButton(
              action: action,
              showsKeys: width >= searchControlsNarrowWidth,
              color: color,
            ),
        if (controls.onMore case final onMore?)
          Tooltip(
            message: searchMoreActionsLabel,
            child: TextButton(
              style: TextButton.styleFrom(
                foregroundColor: named ? context.colors.contentInfo : color,
                minimumSize: const Size(34, 34),
                padding: const EdgeInsets.symmetric(horizontal: 7),
              ),
              onPressed: onMore,
              child: named
                  ? const Text("Actions")
                  : const Icon(Icons.more_horiz_rounded, size: 20),
            ),
          ),
      ],
    );
  }
}

/// Names the button that lists every action of a result.
const searchMoreActionsLabel = "More actions";

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.action,
    required this.showsKeys,
    required this.color,
  });

  final SearchResultControl action;
  final bool showsKeys;
  final Color color;

  @override
  Widget build(BuildContext context) => TextButton(
    style: TextButton.styleFrom(
      foregroundColor: context.colors.contentPrimary,
      minimumSize: const Size(0, 34),
      padding: EdgeInsets.symmetric(horizontal: context.spacing.space2),
      textStyle: Theme.of(context).textTheme.labelMedium,
    ),
    onPressed: action.onPressed,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 6,
      children: [
        if (showsKeys && action.icon != null)
          Icones(action.icon, size: 15, color: color),
        Text(action.label),
      ],
    ),
  );
}

part of "query_bar.dart";

/// The name assistive technology reads for the open suggestion list.
const querySuggestionsSemanticLabel = "Query suggestions";

/// Names the selector whose values make up all [suggestions], such as "Type"
/// for `type:`. Null when the list holds anything else, so each suggestion has
/// to name its own kind.
String? _suggestionHeading(
  List<QuerySuggestion> suggestions,
  List<QuerySelectorDefinition> selectors,
) {
  final selectorIds = {
    for (final suggestion in suggestions)
      switch (suggestion) {
        SelectorValueSuggestion(:final selectorId) => selectorId,
        SelectorKeySuggestion() || OperatorSuggestion() => null,
      },
  };
  final selectorId = selectorIds.singleOrNull;
  if (selectorId == null) return null;

  final key = selectors
      .whereType<KeyValueSelectorDefinition>()
      .firstWhereOrNull((selector) => selector.id == selectorId)
      ?.key;
  // A symbol such as `#` has no name of its own.
  final name = key?.replaceAll(RegExp(r"[^\p{L}\p{N}]+$", unicode: true), "");
  return (name?.nullIfEmpty ?? selectorId).titleCase();
}

/// Shows [suggestions] under [heading], or with the kind of each suggestion
/// beside it when there is no heading.
Widget _buildSuggestionPanel({
  required BuildContext context,
  required List<QuerySuggestion> suggestions,
  required String? heading,
  required String? warning,
  required int? activeSuggestionIndex,
  required ValueChanged<QuerySuggestion> onTapSuggestion,
  required ValueChanged<int> onHoverIndex,
}) {
  final theme = Theme.of(context);
  final menuStyle = theme.dropdownMenuTheme.menuStyle ?? const MenuStyle();
  final states = <WidgetState>{};
  final shape =
      menuStyle.shape?.resolve(states) ??
      RoundedRectangleBorder(borderRadius: context.shapes.mediumBorderRadius);
  final padding =
      menuStyle.padding?.resolve(states) ??
      EdgeInsets.symmetric(
        horizontal: context.spacing.space1,
        vertical: context.spacing.space1,
      );

  final backgroundColor =
      menuStyle.backgroundColor?.resolve(states) ?? theme.colorScheme.surface;

  return Material(
    key: ValueKey(suggestions.key),
    color: backgroundColor,
    shape: shape,
    clipBehavior: Clip.antiAlias,
    child: Semantics(
      label: querySuggestionsSemanticLabel,
      container: true,
      explicitChildNodes: true,
      child: Padding(
        padding: padding,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (heading != null)
              Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: context.spacing.space2,
                  vertical: context.spacing.space1,
                ),
                child: Semantics(
                  header: true,
                  child: Text(
                    heading,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: context.colors.contentSecondary,
                    ),
                  ),
                ),
              ),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: suggestions.length + (warning == null ? 0 : 1),
                itemBuilder: (context, index) {
                  if (warning != null && index == suggestions.length) {
                    return Padding(
                      padding: EdgeInsets.all(context.spacing.space2),
                      child: Text(
                        warning,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: context.colors.contentWarning,
                        ),
                      ),
                    );
                  }
                  final suggestion = suggestions[index];
                  final isActive = activeSuggestionIndex == index;

                  return MouseRegion(
                    onEnter: (_) => onHoverIndex(index),
                    child: MenuItemButton(
                      style: _suggestionItemStyle(context, isActive: isActive),
                      trailingIcon: heading != null
                          ? null
                          : Text(
                              _suggestionTypeLabel(suggestion),
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                      requestFocusOnHover: false,
                      onPressed: () => onTapSuggestion(suggestion),
                      child: Text(
                        suggestion.label,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

ButtonStyle? _suggestionItemStyle(
  BuildContext context, {
  required bool isActive,
}) {
  if (!isActive) {
    return null;
  }

  final themeStyle = MenuButtonTheme.of(context).style;
  final defaultStyle = const MenuItemButton().defaultStyleOf(context);

  Color? resolveFocusedColor(WidgetStateProperty<Color?>? property) {
    return property?.resolve(<WidgetState>{WidgetState.focused});
  }

  final focusedForegroundColor = resolveFocusedColor(
    themeStyle?.foregroundColor ?? defaultStyle.foregroundColor,
  );
  final focusedIconColor = resolveFocusedColor(
    themeStyle?.iconColor ?? defaultStyle.iconColor,
  );
  final focusedOverlayColor = resolveFocusedColor(
    themeStyle?.overlayColor ?? defaultStyle.overlayColor,
  );
  final focusedBackgroundColor =
      resolveFocusedColor(themeStyle?.backgroundColor) ??
      Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.12);

  return (themeStyle ?? const ButtonStyle()).copyWith(
    backgroundColor: WidgetStatePropertyAll<Color>(focusedBackgroundColor),
    foregroundColor: focusedForegroundColor == null
        ? null
        : WidgetStatePropertyAll<Color>(focusedForegroundColor),
    iconColor: focusedIconColor == null
        ? null
        : WidgetStatePropertyAll<Color>(focusedIconColor),
    overlayColor: focusedOverlayColor == null
        ? null
        : WidgetStatePropertyAll<Color>(focusedOverlayColor),
  );
}

String _suggestionTypeLabel(QuerySuggestion suggestion) {
  return switch (suggestion) {
    SelectorKeySuggestion() => "Selector",
    SelectorValueSuggestion() => "Value",
    OperatorSuggestion() => "Operator",
  };
}

bool _isSelectorOrOperatorSuggestion(QuerySuggestion suggestion) {
  return switch (suggestion) {
    SelectorKeySuggestion() => true,
    OperatorSuggestion() => true,
    _ => false,
  };
}

bool _shouldShowHelperRow(List<QuerySuggestion> suggestions) {
  if (suggestions.isEmpty) {
    return false;
  }

  return suggestions.every(_isSelectorOrOperatorSuggestion);
}

_HelperBadgeData _helperBadgeData(
  List<QuerySuggestion> suggestions, {
  int maxItems = 8,
}) {
  assert(maxItems > 0, "maxItems must be greater than zero");

  final uniqueLabels = <String>[];
  final seenLabels = <String>{};

  for (final suggestion in suggestions) {
    if (!_isSelectorOrOperatorSuggestion(suggestion)) {
      continue;
    }

    if (seenLabels.add(suggestion.label)) {
      uniqueLabels.add(suggestion.label);
    }
  }

  if (uniqueLabels.length <= maxItems) {
    return _HelperBadgeData(labels: uniqueLabels, hiddenCount: 0);
  }

  return _HelperBadgeData(
    labels: uniqueLabels.take(maxItems).toList(growable: false),
    hiddenCount: uniqueLabels.length - maxItems,
  );
}

Widget _buildHelperBadge(BuildContext context, String label, {Key? key}) {
  final colors = Theme.of(context).colorScheme;

  return Container(
    key: key,
    padding: EdgeInsets.symmetric(
      horizontal: context.spacing.space1,
      vertical: 1,
    ),
    decoration: BoxDecoration(
      color: colors.surfaceContainerHighest,
      borderRadius: context.shapes.smallBorderRadius,
    ),
    child: Text(
      label,
      style: Theme.of(context).textTheme.labelSmall
          ?.copyWith(color: colors.onSurfaceVariant),
    ),
  );
}

class _HelperBadgeData {
  const _HelperBadgeData({required this.labels, required this.hiddenCount});

  final List<String> labels;
  final int hiddenCount;
}

part of "query_bar.dart";

class _QueryBarView extends StatelessWidget {
  const _QueryBarView({required this.bar, required this.controller});

  final QueryBar bar;
  final _QueryBarController controller;

  /// The bar's look with its first error, or else its first warning.
  ///
  /// A warning leaves the query usable, so it never puts the field in its error
  /// state.
  FieldLook _lookWithIssue(BuildContext context) {
    final issues = controller.issues;
    final issue =
        issues.firstWhereOrNull(
          (issue) => issue.severity == QuerySeverity.error,
        ) ??
        issues.firstOrNull;
    return switch (issue) {
      null => bar.look,
      final issue when issue.severity == QuerySeverity.error =>
        bar.look.copyWith(error: issue.message),
      final issue => bar.look.copyWith(warning: issue.message),
    };
  }

  void _clear() {
    controller.textController.clear();
    controller.onQueryChanged("");
    controller.inputFieldController.requestInputFocus();
  }

  @override
  Widget build(BuildContext context) {
    return ManagedActionSet(
      shortcuts: controller.shortcuts,
      child: AnimatedSize(
        duration: 300.ms,
        curve: Curves.easeInOut,
        alignment: Alignment.topCenter,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          // Inside a field, text without help below it stays centered.
          spacing:
              controller.helperVisible ||
                  SearchResultLayout.of(context) == SearchResultLayout.palette
              ? context.spacing.space1
              : 0,
          children: [
            Actions(
              actions: {
                if (bar.onCancel case final cancel?)
                  CancelIntent: CallbackAction<CancelIntent>(
                    onInvoke: (_) {
                      cancel();
                      return null;
                    },
                  ),
              },
              child: AnchoredOverlayPortal(
                visible: controller.popupVisible,
                config: const AnchoredOverlayConfig(
                  preferredSide: AnchoredOverlaySide.bottom,
                  spacing: 4,
                  sharedAxisConstraintMode:
                      SharedAxisConstraintMode.matchAnchor,
                ),
                child: EditorTextField(
                  inputFieldController: controller.inputFieldController,
                  controller: controller.textController,
                  style: bar.style,
                  textAlign: bar.textAlign,
                  autofocus: bar.autofocus,
                  look: _lookWithIssue(context).copyWith(
                    trailing: bar.trailing?.call(
                      context,
                      controller.textController.text.isEmpty ? null : _clear,
                    ),
                  ),
                  maxLines: null,
                  inputFormatters: [
                    FilteringTextInputFormatter.deny(RegExp(r"[\n\r]")),
                  ],
                  textFieldActions: [
                    ...?bar.textFieldActions,
                    ...controller.shortcuts,
                  ],
                  selectAllOnFocus: bar.selectAllOnFocus,
                  onDismiss: bar.onDismiss,
                  onChanged: controller.onQueryChanged,
                  onSubmitted: controller.onSubmitted,
                ),
                overlayBuilder: (context, _) => _buildSuggestionPanel(
                  context: context,
                  suggestions: controller.suggestions,
                  heading: controller.suggestionHeading,
                  warning: controller.completionWarning,
                  activeSuggestionIndex: controller.activeSuggestionIndex,
                  onTapSuggestion: controller.applySuggestion,
                  onHoverIndex: controller.onHoverIndex,
                ),
              ),
            ),
            _QueryBarHelperRow(
              visible: controller.helperVisible,
              badges: controller.helperBadges,
            ),
          ],
        ),
      ),
    );
  }
}

class _QueryBarHelperRow extends StatelessWidget {
  const _QueryBarHelperRow({required this.visible, required this.badges});

  final bool visible;
  final _HelperBadgeData badges;

  @override
  Widget build(BuildContext context) {
    return ClipRect(
      child: AnimatedSwitcher(
        duration: 420.ms,
        reverseDuration: 180.ms,
        switchInCurve: Curves.linear,
        switchOutCurve: Curves.linear,
        transitionBuilder: (child, animation) =>
            ElasticMessageTransition(animation: animation, child: child),
        child: !visible
            ? null
            : Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: context.spacing.space2,
                ),
                child: Text.rich(
                  TextSpan(
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                    children: [
                      TextSpan(text: "You can use: "),
                      for (final label in badges.labels) ...[
                        WidgetSpan(
                          alignment: PlaceholderAlignment.middle,
                          child: _buildHelperBadge(
                            context,
                            label,
                            key: ValueKey("query_bar_helper_badge_$label"),
                          ),
                        ),
                        TextSpan(text: ", "),
                      ],
                      if (badges.hiddenCount > 0)
                        WidgetSpan(
                          alignment: PlaceholderAlignment.middle,
                          child: _buildHelperBadge(
                            context,
                            "+${badges.hiddenCount}",
                            key: const ValueKey(
                              "query_bar_helper_badge_overflow",
                            ),
                          ),
                        ),
                      TextSpan(text: "to filter results."),
                      if (context.isTablet || context.isDesktop) ...[
                        TextSpan(text: " Press "),
                        WidgetSpan(
                          alignment: PlaceholderAlignment.middle,
                          // The line around it already scales an inline widget.
                          child: MediaQuery.withNoTextScaling(
                            child: CommandKeysDisplay(FieldCommands.useResult),
                          ),
                        ),
                        TextSpan(text: " to select first result."),
                      ],
                    ],
                  ),
                ),
              ),
      ),
    );
  }
}

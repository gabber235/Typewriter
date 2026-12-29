import "package:typewriter_panel/typewriter_panel.dart";

/// Shows the current command outcome for the selected search result.
class SearchCommandInfo extends HookConsumerWidget {
  const SearchCommandInfo({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.watch(searchProvider)!;
    final state = controller.commandState;
    final commandId = switch (state) {
      SearchCommandIdle() => null,
      SearchCommandRunning(:final command) => command,
      SearchCommandCompleted(:final command) => command,
      SearchCommandFailed(:final command) => command,
    };
    final command = commandId == null ? null : controller.command(commandId);
    final presentation = command?.presentation;

    final child = switch (state) {
      SearchCommandIdle() => const SizedBox.shrink(key: ValueKey("idle")),
      SearchCommandRunning() => _running(
        presentation,
      ).animate(key: const ValueKey("info")),
      SearchCommandCompleted() =>
        Admonition.success(
              icon: ElasticSwitcher(
                child: Icones(
                  presentation?.icon ?? MaterialSymbols.check_circle_rounded,
                ),
              ),
              child: Text("Completed ${presentation?.label ?? "command"}"),
            )
            .animate(key: const ValueKey("info"))
            .shimmer(
              color: context.colors.success.withValues(alpha: 0.7),
              duration: 750.ms,
              curve: Curves.easeInOutCubic,
            ),
      SearchCommandFailed(:final message, :final details) => Admonition.danger(
        child: Wrap(
          spacing: context.spacing.space3,
          runSpacing: context.spacing.space1,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SelectableText(message),
            if (details.isNotEmpty)
              Button(
                label: "Copy support details",
                icon: const Icones(MaterialSymbols.content_copy),
                size: ButtonSize.small,
                strength: ButtonStrength.plain,
                onPressed: () =>
                    Actions.invoke(context, CopySupportDetailsIntent(details)),
              ),
          ],
        ),
      ).animate(key: const ValueKey("info")).shakeX(),
    };

    return AnimatedSwitcher(
      duration: 750.ms,
      switchInCurve: Curves.linear,
      switchOutCurve: Curves.linear,
      transitionBuilder: (child, animation) =>
          RowTransition(animation: animation, child: child),
      child: child,
    );
  }

  Admonition _running(SearchCommandPresentation? presentation) {
    final icon = ElasticSwitcher(
      child: Builder(
        builder: (context) {
          final iconTheme = IconTheme.of(context);
          final iconSize = iconTheme.size ?? 24.0;
          return SizedBox(
            width: iconSize,
            height: iconSize,
            child: CircularProgressIndicator(
              color: iconTheme.color,
              strokeWidth: 3,
              padding: EdgeInsets.all(context.spacing.space1),
            ),
          );
        },
      ),
    );
    return Admonition.info(
      icon: icon,
      child: Text("Running ${presentation?.label ?? "command"}..."),
    );
  }
}

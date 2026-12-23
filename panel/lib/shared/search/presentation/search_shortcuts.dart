import "package:typewriter_panel/typewriter_panel.dart";

/// Adds keyboard commands for the current preview and source result tree.
///
/// Preview commands are exposed while a result is active, and the new order of
/// the results while a source holds one back. Control plus digit
/// shortcuts activate the first nine results of the shown groups, including
/// descendants of collapsed sections.
class SearchShortcuts extends HookConsumerWidget {
  const SearchShortcuts({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.watch(searchProvider)!;
    final currentPreview = controller.currentPreview;

    final commandState = controller.commandState;
    final commandsBusy = commandState is SearchCommandRunning;

    final List<ActionShortcut> shortcuts;
    if (currentPreview == null) {
      shortcuts = [];
    } else {
      final commands = controller.commandsFor(currentPreview);
      final commandResults = switch (commandState) {
        SearchCommandIdle() => null,
        SearchCommandRunning(:final resultIds) => resultIds,
        SearchCommandCompleted(:final resultIds) => resultIds,
        SearchCommandFailed(:final resultIds) => resultIds,
      };
      final commandConcernsThis =
          commandResults?.contains(currentPreview.id) ?? false;

      void execute(SearchCommandId commandId) {
        controller.executeCommand(commandId, resultId: currentPreview.id);
      }

      Widget? commandIcon(SearchCommand command) {
        if (commandConcernsThis &&
            commandsBusy &&
            commandState.command == command.id) {
          return Builder(
            builder: (context) {
              final iconTheme = IconTheme.of(context);
              final iconSize = iconTheme.size ?? 24.0;
              final color = iconTheme.color;
              return SizedBox(
                width: iconSize,
                height: iconSize,
                child: CircularProgressIndicator(
                  color: color,
                  strokeWidth: 2,
                  padding: const EdgeInsets.all(2),
                ),
              );
            },
          );
        }
        if (command.presentation.icon != null) {
          return Icones(command.presentation.icon);
        }
        return null;
      }

      shortcuts = [
        for (final resolved in commands)
          ActionShortcut(
            id: "search_result_${currentPreview.id}_${resolved.command.id.value}",
            label: resolved.command.presentation.label,
            icon: ElasticSwitcher(child: commandIcon(resolved.command)),
            description: "",
            activators: [?resolved.command.presentation.shortcut],
            priority: resolved.command.presentation.priority,
            onInvoke: commandsBusy || resolved.state is! SearchCommandEnabled
                ? null
                : (_) => execute(resolved.command.id),
          ),
        ActionShortcut(
          id: "search_result_${currentPreview.id}_select",
          label: controller.isSelected(currentPreview.id)
              ? "Deselect"
              : "Select",
          description: "Toggle selection for this result",
          activators: [SingleActivator(LogicalKeyboardKey.space)],
          priority: 0,
          onInvoke: (_) => controller.toggleSelected(currentPreview.id),
        ),
      ];
    }

    if (controller.newOrderNotice != null) {
      shortcuts.add(
        ActionShortcut(
          id: "search_show_new_order",
          label: searchNewOrderLabel,
          description: "Put the results in the order they have now",
          // Browsers and desktops use Control or Command with most letters,
          // and Control or Command with Enter opens the selected resource.
          // Shift with Space would get in the way of typing.
          activators: const [
            SingleActivator(LogicalKeyboardKey.enter, shift: true),
            SingleActivator(LogicalKeyboardKey.numpadEnter, shift: true),
          ],
          priority: 0,
          onInvoke: (_) => controller.showNewOrder(),
        ),
      );
    }

    final fastLinks = controller.shownNodes
        .walk()
        .whereType<SearchResultNode>()
        .map((node) => node.result)
        .take(9)
        .indexed
        .map((e) {
          final (index, result) = e;
          if (controller.activationState(result) is! SearchActivationEnabled) {
            return null;
          }
          return ActionShortcut(
            id: "search_result_${result.id}_activate",
            label: "Open ${result.title ?? result.type.label}",
            description: "",
            activators: [
              AdaptiveSingleActivator(
                LogicalKeyboardKey(LogicalKeyboardKey.digit1.keyId + index),
                control: true,
              ),
              AdaptiveSingleActivator(
                LogicalKeyboardKey(LogicalKeyboardKey.numpad1.keyId + index),
                control: true,
              ),
            ],
            priority: 0,
            show: false,
            onInvoke: controller.isBusy
                ? null
                : (_) => controller.activate(result),
          );
        })
        .nonNulls
        .toList();

    shortcuts.addAll(fastLinks);

    return ManagedActionSet(shortcuts: shortcuts, child: child);
  }
}

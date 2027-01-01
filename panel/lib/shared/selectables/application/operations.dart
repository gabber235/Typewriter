import "package:typewriter_panel/typewriter_panel.dart";

const coreSelectionOperations = <SelectionOperation>[
  OpenOperation(),
  UnbindOperation(),
];

/// Defines an action available for the current resolved selection.
///
/// Instances are registered through a [SelectionOperationSource]. Availability is
/// evaluated against the resolved selection, while execution reads the latest
/// provider state at invocation so menus, shortcuts and inspector controls share
/// one operation implementation. An operation may retain that captured batch
/// while awaiting confirmation.
abstract class SelectionOperation {
  const SelectionOperation();

  /// Human readable label displayed in menus and buttons.
  String get name;

  /// Human readable description displayed in tooltips and shortcut displays.
  String get description;

  /// Whether this operation is offered among the inspector controls.
  bool get showInInspector => true;

  /// Whether this only stands for operations that are still asked for.
  bool get isPending => false;

  /// Whether this takes something away for good, so it stands after the rest.
  bool get destroys => false;

  /// The menu section this operation belongs to. Menus separate neighboring
  /// operations of different groups; null groups operations together.
  Object? get menuGroup => null;

  /// Asks a person to hold whatever starts this operation, or null when a
  /// press is enough.
  ButtonHold? get hold => null;

  /// Returns whether this operation is valid for [selection].
  ///
  /// Callers use this as a fast, side effect free availability check. An empty
  /// selection is not executable.
  bool canExecuteOn(List<Selectable> selection);

  /// Executes against the latest resolved selection in [ref].
  ///
  /// Implementations may mutate model state, emit provider changes, or trigger
  /// UI effects. The caller may await the returned [Future]. Availability is
  /// checked before invocation. A confirmation flow can retain the selection
  /// captured when the operation begins.
  FutureOr<void> executeOn(WidgetRef ref);

  /// Builds the context menu item that invokes this operation.
  ///
  /// The item is created only after [canExecuteOn] filtering. Keep construction
  /// cheap and side effect free; the callback may perform the actual work.
  MenuItem menuItem(WidgetRef ref);

  /// Builds the inspector control for this operation and [selection].
  ///
  /// The selection supplies presentation details such as the item count. The
  /// control invokes [executeOn] through its [WidgetRef] when activated.
  Widget inspectorButton(List<Selectable> selection);
}

abstract class ShortcutableOperation extends SelectionOperation {
  const ShortcutableOperation();

  /// The command that runs this operation from the keyboard.
  Command get command;

  /// What the keys and the action row do with [selection].
  ActionShortcut shortcutFor(List<Selectable> selection) => ActionShortcut(
    command: command,
    label: name,
    description: description,
    onInvoke: executeOn,
    // The most likely thing to do stands closest.
    priority: command == ItemCommands.mainAction ? 11 : 10,
  );
}

/// Resolves capability requirements and callbacks across a selectable batch.
extension SelectionCapabilitySelectionX on Iterable<Selectable> {
  /// Whether every item exposes a capability of type [T].
  ///
  /// Returns false for an empty iterable.
  bool allHaveCapability<T extends SelectionCapability>() =>
      isNotEmpty && every((s) => s.capabilities.any((o) => o is T));

  /// Collects capabilities of type [T] in selection order.
  Iterable<T> collectCapabilities<T extends SelectionCapability>() =>
      expand((s) => s.capabilities.whereType<T>());

  /// Collects each capability of type [T] with its owning selectable.
  Iterable<(Selectable, T)>
  collectCapabilitiesWithSelectables<T extends SelectionCapability>() =>
      expand((s) => s.capabilities.whereType<T>().map((o) => (s, o)));
}

/// Filters registered operations to those valid for [selected].
///
/// A null or empty resolved selection produces an empty list. This shared
/// filter drives inspector controls, context menu items, and keyboard
/// shortcuts, so all entry points use the same availability rules.
List<SelectionOperation> availableSelectionOperations(
  List<SelectionOperation> operations,
  List<Selectable>? selected,
) {
  if (selected == null) return [];
  if (selected.isEmpty) return [];
  return operations
      .where((operation) => operation.canExecuteOn(selected))
      .toList();
}

/// Menu items for [operations] in their order, with a divider at every change
/// of [SelectionOperation.menuGroup].
List<MenuItem> selectionOperationMenuItems(
  Iterable<SelectionOperation> operations,
  WidgetRef ref,
) {
  final items = <MenuItem>[];
  Object? group;
  for (final (index, operation) in operations.indexed) {
    if (index > 0 && operation.menuGroup != group) {
      items.add(const MenuItem.divider());
    }
    group = operation.menuGroup;
    items.add(operation.menuItem(ref));
  }
  return items;
}

/// Names what an operation is about to change: the item itself, or how many.
String describeSelection(List<Selectable> selection) =>
    selection.length == 1 ? selection.single.name : "${selection.length} items";

/// Shows per item failures collected during a batch operation on [selection].
///
/// Successful items are handled by the operation before this dialog opens.
/// The dialog reports only failures and leaves recovery decisions to the
/// operation's caller.
Future<void> showOperationErrorsPopup(
  BuildContext context,
  List<(Selectable, Object)> errors,
  List<Selectable> selection,
  String operationName,
) async {
  final subject = selection.length == 1
      ? describeSelection(selection)
      : "${errors.length} of ${describeSelection(selection)}";
  await showAdvancedDialog<void>(
    context: context,
    builder: (context) {
      return AlertDialog(
        titlePadding: const EdgeInsets.only(
          left: 24,
          top: 16,
          right: 8,
          bottom: 0,
        ),
        title: Row(
          children: [
            Expanded(
              child: Text("Could not ${operationName.toLowerCase()} $subject"),
            ),
            Button.icon(
              autofocus: true,
              label: "Close",
              command: NavigationCommands.dismiss,
              icon: const Icon(Icons.close),
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 8,
              children: [
                for (final (selectable, err) in errors)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 2,
                      children: [
                        Text(
                          selectable.name,
                          style: Theme.of(context).textTheme.labelMedium!
                              .copyWith(
                                color: Theme.of(context).colorScheme.onSurface,
                              ),
                        ),
                        Text(
                          err.toString(),
                          style: Theme.of(context).textTheme.bodyMedium!
                              .copyWith(
                                color: context.colors.contentDanger,
                                fontSize: 12,
                              ),
                        ),
                        const Divider(height: 8),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

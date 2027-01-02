import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// Puts something around the selection that carries it from then on.
final class SurroundOperation extends ShortcutableOperation {
  const SurroundOperation({
    required this.scope,
    required this.resources,
    this.canMutate,
  });

  /// The operation for [resources], or null when nothing can stand around them.
  static SurroundOperation? of(
    AuthoringDocument document,
    AuthoringScope scope,
    List<skir.ResourceId> resources, {
    bool Function()? canMutate,
  }) =>
      document.answer((
        #ground,
        resources.map((it) => it.value).join(" "),
      ), (it) => it.groundAround(resources) == null)
      ? null
      : SurroundOperation(
          scope: scope,
          resources: resources,
          canMutate: canMutate,
        );

  final AuthoringScope scope;
  final List<skir.ResourceId> resources;
  final bool Function()? canMutate;

  bool get _enabled => canMutate?.call() ?? true;

  @override
  Command get command => BoardCommands.surround;
  @override
  String get name => command.label;
  @override
  String get description => command.description;
  @override
  bool get showInInspector => false;
  @override
  Object get menuGroup => ResourceOperationMenuGroup.organize;
  @override
  bool canExecuteOn(List<Selectable> selection) => true;

  @override
  Future<void> executeOn(WidgetRef ref) async {
    if (!_enabled || !ref.context.mounted) return;
    final aim = ref
        .read(realmEditingProvider(scope))
        .document
        .groundAround(resources);
    if (aim == null) return;
    await ref.createSelectedResource(context: ref.context, aim: aim);
  }

  @override
  MenuItem menuItem(WidgetRef ref) => MenuItem(
    label: name,
    icon: const Icon(Icons.select_all_rounded),
    command: _enabled ? command : null,
    onPressed: _enabled ? () => executeOn(ref) : null,
  );

  @override
  Widget inspectorButton(List<Selectable> selection) => const SizedBox.shrink();
}

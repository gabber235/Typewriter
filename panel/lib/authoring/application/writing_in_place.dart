import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "writing_in_place.g.dart";

/// The resource somebody writes on right where it stands, or null.
@riverpod
class WritingInPlace extends _$WritingInPlace {
  @override
  skir.ResourceId? build(AuthoringScope scope) => null;

  void start(skir.ResourceId resource) {
    if (state == resource) return;
    // What was just made is drawn a moment later, so this waits for it.
    final waiting = ref.keepAlive();
    ref.onAddListener(waiting.close);
    state = resource;
  }

  /// Ends it, unless writing went on somewhere else already.
  void finish(skir.ResourceId resource) {
    if (state == resource) state = null;
  }
}

extension InPlaceEditors on CheckedEditorCatalog {
  /// Whether a [type] can be written where it stands.
  bool isWrittenInPlace(skir.TypeSelection type) =>
      declaresPresentation(type, skir.PresentationRole.itemEditor);
}

/// Lets a person write on one resource right where it stands. The main action
/// of what has an editor of its own there.
final class WriteInPlaceOperation extends ShortcutableOperation {
  const WriteInPlaceOperation(this.resource);

  final AuthoringResourceIdentifier resource;

  @override
  Command get command => ItemCommands.mainAction;
  @override
  String get name => "Write";
  @override
  String get description => "Change the words where they stand";
  @override
  bool get showInInspector => false;
  @override
  Object get menuGroup => ResourceOperationMenuGroup.navigation;
  @override
  bool canExecuteOn(List<Selectable> selection) => true;
  @override
  void executeOn(WidgetRef ref) => ref
      .read(writingInPlaceProvider(resource.scope).notifier)
      .start(resource.resourceId);
  @override
  MenuItem menuItem(WidgetRef ref) => MenuItem(
    label: name,
    icon: const Icon(Icons.edit_rounded),
    command: command,
    onPressed: () => executeOn(ref),
  );
  @override
  Widget inspectorButton(List<Selectable> selection) => const SizedBox.shrink();
}

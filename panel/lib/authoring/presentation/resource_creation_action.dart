import "package:typewriter_panel/typewriter_panel.dart";

/// Creates resources in the selected Realm.
///
/// Each invocation rereads the current scope and catalog, so a change between
/// build and invocation is respected.
extension ResourceCreationActions on WidgetRef {
  /// Creates what [aim] asks for and reveals it. With several things to choose
  /// from the main search opens on them, and this ends at once.
  Future<void> createSelectedResource({
    required BuildContext context,
    required CreationAim aim,
  }) async {
    final choices = _choicesOf(aim);
    if (choices.length != 1) {
      unawaited(read(creationAskedProvider.notifier).ask(aim));
      return;
    }
    await _create(context, aim, choices.single);
  }

  /// Like [createSelectedResource], but ends when the person chose or left, for
  /// what has to stay on screen until then.
  Future<void> askForResource({
    required BuildContext context,
    required CreationAim aim,
  }) => switch (_choicesOf(aim)) {
    [final only] => _create(context, aim, only),
    _ => read(creationAskedProvider.notifier).ask(aim),
  };

  List<CreationChoice> _choicesOf(CreationAim aim) {
    final catalog = read(selectedWorkingAuthoringDocumentProvider)
        .value
        ?.catalog;
    if (catalog == null) throw StateError("Resource creation is unavailable");
    return aim.choices(catalog);
  }

  Future<void> _create(
    BuildContext context,
    CreationAim aim,
    CreationChoice choice,
  ) =>
      read(resourceCreationProvider(read(selectedAuthoringScopeProvider)!))
          .createOwnedResource(
            context: context,
            type: choice.configuration.definition,
            configuration: choice.configuration,
            owner: aim.owner,
            supplied: aim.supplied,
            also: aim.also,
          );
}

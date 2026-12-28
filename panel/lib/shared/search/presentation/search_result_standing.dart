import "package:typewriter_panel/typewriter_panel.dart";

part "search_result_standing.freezed.dart";

/// Everything the [SearchController] says about one result.
///
/// The controller tells its listeners about every letter and every move of the
/// mark. A row that watches only its own standing builds again when something
/// about its result changed, and not with all other rows.
@freezed
abstract class SearchResultStanding with _$SearchResultStanding {
  const factory SearchResultStanding({
    required bool selected,

    /// Whether the keys apply to this result.
    required bool marked,

    /// What activating it does, null when it cannot be activated now.
    required String? verb,
    required List<ResolvedSearchCommand> commands,

    /// The [commands] besides the one that activating it runs.
    required List<ResolvedSearchCommand> secondary,
    required SearchCommandExecutionState commandState,
    required bool busy,
  }) = _SearchResultStanding;

  factory SearchResultStanding.of(
    SearchController<dynamic> controller,
    SearchResult result,
    SearchResultLayout layout,
  ) => SearchResultStanding(
    selected: controller.isSelected(result.id),
    marked:
        switch (layout) {
          SearchResultLayout.palette => controller.submitTarget?.id,
          SearchResultLayout.inline => controller.currentPreview?.id,
        } ==
        result.id,
    verb: controller.activationState(result) is SearchActivationEnabled
        ? controller.verbFor(result)
        : null,
    commands: controller.commandsFor(result),
    secondary: controller.secondaryCommandsFor(result),
    commandState: controller.commandState,
    busy: controller.isBusy,
  );
}

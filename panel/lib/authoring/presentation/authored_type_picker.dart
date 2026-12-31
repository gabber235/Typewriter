import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// Asks which concrete type to create for [expected], with one choice per
/// type argument a creator can pick. A single choice needs no question.
Future<skir.TypeSelection?> showCreationConcreteTypePicker(
  BuildContext context, {
  required skir.TypeSelection expected,
  required CheckedEditorCatalog catalog,
  String initialQuery = "",
  ValueChanged<String>? onQueryChanged,
  VoidCallback? onBack,
  Future<void>? cancelled,
}) async {
  final candidates = catalog.concreteCreationChoices(expected)
    ..sort((left, right) => left.label.compareTo(right.label));
  if (candidates.length == 1) return candidates.single.configuration;
  final chosen = await showTypeSearch(
    context,
    searchHint: "Choose what to create",
    initialQuery: initialQuery,
    onQueryChanged: onQueryChanged,
    onBack: onBack,
    cancelled: cancelled,
    candidates: candidates,
    entry: (choice) => TypeSearchEntry(
      id: typeSelectionSearchId(choice.configuration),
      label: choice.label,
      display: choice.display,
    ),
  );
  return chosen?.configuration;
}

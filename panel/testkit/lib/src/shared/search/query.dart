import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/src/shared/sample_colors.dart";

const List<String> _roleSuggestionValues = ["admin", "editor", "viewer"];
const List<String> _statusSuggestionValues = ["active", "archived", "draft"];
const List<String> _typeSuggestionValues = ["quest", "book", "chapter"];

final List<QuerySelectorDefinition> mockQuerySelectors = [
  KeyValueSelectorDefinition(
    id: "tag",
    key: "#",
    multiplicity: QueryMultiplicity.single,
    value: QuerySelectorValue.enumValue(_typeSuggestionValues),
    color: sampleColors[4],
  ),
  KeyValueSelectorDefinition(
    id: "user",
    key: "@",
    value: QuerySelectorValue.enumValue(_roleSuggestionValues),
    color: sampleColors[6],
  ),
  KeyValueSelectorDefinition(id: "free", key: "~"),
  KeyValueSelectorDefinition(
    id: "name",
    key: "name:",
    multiplicity: QueryMultiplicity.single,
  ),
  KeyValueSelectorDefinition(
    id: "id",
    key: "id:",
    multiplicity: QueryMultiplicity.single,
    color: sampleColors[7],
  ),
  KeyValueSelectorDefinition(
    id: "role",
    key: "role:",
    value: QuerySelectorValue.enumValue(_roleSuggestionValues),
    color: sampleColors[6],
  ),
  KeyValueSelectorDefinition(
    id: "status",
    key: "status:",
    value: QuerySelectorValue.enumValue(_statusSuggestionValues),
    color: sampleColors[8],
  ),
  KeyValueSelectorDefinition(
    id: "type",
    key: "type:",
    multiplicity: QueryMultiplicity.single,
    value: QuerySelectorValue.enumValue(_typeSuggestionValues),
    color: sampleColors[4],
  ),
];

/// The color [mockQuerySelectors] give the selector [id], null when it has
/// none and takes the theme's.
Color? mockQuerySelectorColor(String id) => mockQuerySelectors
    .whereType<KeyValueSelectorDefinition>()
    .firstWhere((selector) => selector.id == id)
    .color;

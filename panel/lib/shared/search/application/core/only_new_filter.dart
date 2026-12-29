import "package:typewriter_panel/typewriter_panel.dart";

/// Leaves only what a person can create. A source that offers something new
/// declares it, and every other source drops out by itself.
const onlyNewSelector = KeyValueSelectorDefinition(
  id: "only",
  key: "only:",
  multiplicity: QueryMultiplicity.single,
  value: QuerySelectorValue.enumValue(["new"]),
  name: "Only new",
  icon: IconValue.iconify("material-symbols:add-rounded"),
  description: "Only show what you can create",
);

const onlyNewFilter = SearchFilter(onlyNewSelector, SearchFilterValue("new"));

extension OnlyNewQuery on SearchQueryContext {
  bool get onlyNew =>
      selectors.any((selector) => selector.selectorId == onlyNewSelector.id);
}

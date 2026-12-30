import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

const realmSearchResultType = SearchResultType(
  id: "realm",
  rowRendererId: "realm",
  label: "Realm",
);

/// Finds the supplied Realms by name without probing whether they are running.
/// Commands separately gate opening a Realm on its availability.
SearchSource realmsSearchSource(
  ValueListenable<AsyncValue<List<skir.RealmInstance>>> realms,
) =>
    ListedSearchSource(
          title: "Realms",
          items: realms,
          resultOf: (realm) => SearchResult(
            id: realm.realmId.toSurrealQl(),
            type: realmSearchResultType,
            title: realm.realmId.toSurrealQl(),
            payload: realm,
          ),
        )
        .ranked([SearchRankField(text: (result) => result.title, weight: 1)])
        .limited((_) => 10)
        .inSection(id: "realms", title: (_) => "Realms");

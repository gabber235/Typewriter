import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "creation_aim.g.dart";

/// What a person is about to create, before they chose what exactly: something
/// of [type] that joins [owner] and starts with [supplied].
///
/// The main search turns it into filters the person sees and can take out.
/// What they choose while its place still stands there and that [fits] is
/// created for this aim. Anything else is created like from any search.
final class CreationAim {
  const CreationAim({
    required this.type,
    this.owner,
    this.supplied = const [],
    this.fits = _anything,
    this.also,
  });

  final skir.TypeDefinitionId type;

  /// The owning link field it joins.
  final skir.ValueLocation? owner;
  final List<skir.FieldValue> supplied;

  /// Narrows [type] further, such as to what a line on the canvas can lead to.
  final bool Function(CreationChoice choice) fits;

  /// Changes more in the same edit, such as a line to what was created. In its
  /// place, only what this aim [takes] can then be created.
  final void Function(AuthoringEdit edit, skir.ResourceId created)? also;

  static bool _anything(CreationChoice _) => true;

  bool takes(CheckedEditorCatalog catalog, CreationChoice choice) =>
      catalog.nominalDefinitions(choice.configuration).contains(type) &&
      fits(choice);

  /// Everything that can be created for this aim.
  List<CreationChoice> choices(CheckedEditorCatalog catalog) {
    final template = catalog.resourceCreationTemplate(type);
    if (template == null) return const [];
    return [
      for (final choice in catalog.concreteCreationChoices(
        template.configuration,
      ))
        if (catalog.creatableTypes.contains(choice.configuration.definition) &&
            catalog.isFullyChosen(choice.configuration) &&
            fits(choice))
          choice,
    ];
  }

  /// The query that shows [choices] in a search: the place, the type where the
  /// place holds other types too, and only what can be created.
  String query(AuthoringDocument document) {
    final catalog = document.catalog;
    final place = _place(document);
    final othersFit = catalog.creatableTypes
        .map(catalog.beginSelection)
        .any(
          (other) =>
              !catalog.nominalDefinitions(other).contains(type) &&
              (place == null ||
                  catalog
                          .scopeSelectors(other)
                          .any((scope) => scope.key == place.definition.id) &&
                      document.creationContext(other, {
                        place.definition.id: place.value.text,
                      }) is! CreationUnfit),
        );
    return [
      ?place,
      if (othersFit)
        SearchFilter(
          authoringTypeSelector,
          SearchFilterValue(catalog.typeDefinitionName(type)),
        ),
      createAction.filter,
    ].map((filter) => filter.text).join(" ");
  }

  SearchFilter? _place(AuthoringDocument document) => switch (owner) {
    final owner? => document.ownerFilter(owner.resource),
    null => null,
  };

  /// Whether [query] still looks in the place of this aim.
  bool holdsIn(AuthoringDocument document, SearchQueryContext query) =>
      switch (_place(document)) {
        null => !document.catalog.ownerFilters.keys.any(query.hasSelector),
        _ => document.isNamedPlace(owner!.resource, query),
      };
}

/// Hands what a person wants to create to the main search, which opens for it.
@Riverpod(keepAlive: true)
class CreationAsked extends _$CreationAsked {
  @override
  AskedCreation? build() => null;

  /// Ends when the person chose or left the search.
  Future<void> ask(CreationAim aim) {
    final asked = AskedCreation._(aim);
    state = asked;
    return asked._answered.future;
  }
}

/// One time a person asked to create something.
final class AskedCreation {
  AskedCreation._(this.aim);

  final CreationAim aim;
  final _answered = Completer<void>();

  void answered() {
    if (!_answered.isCompleted) _answered.complete();
  }
}

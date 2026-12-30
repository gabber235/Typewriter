import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "deletion_losses.freezed.dart";

/// What a delete takes along or leaves broken, as a person reads each.
@freezed
abstract class DeletionLosses with _$DeletionLosses {
  const factory DeletionLosses({
    /// The links between what is deleted and what stays, which go with it.
    required List<String> links,

    /// Where a formula that stays reads something of what is deleted.
    required List<String> formulas,

    /// The uses of a book that need a look because the book changed.
    @Default([]) List<String> uses,
  }) = _DeletionLosses;

  const DeletionLosses._();

  bool get isEmpty => links.isEmpty && formulas.isEmpty && uses.isEmpty;
}

extension DeletionPreview on AuthoringDocument {
  /// What the resources that are gone in [after] take along from here.
  DeletionLosses lossesIn(AuthoringDocument after) {
    bool gone(skir.ResourceId id) => after.resource(id) == null;
    final severed = links.where(
      (link) => gone(link.first) != gone(link.second),
    );
    final drawn = [
      for (final link in severed)
        if (link.storedAt case final at?) ?storedLink(at),
    ];
    final naming = {
      for (final relation in catalog.snapshot.relations)
        if (relation.namesContent) relation.id,
    };
    final formulas = [
      for (final link in severed)
        if (link.storedAt case final at?
            when naming.contains(link.contract) &&
                !gone(at.resource) &&
                !drawn.any((link) => link.holds(at)))
          _placeOf(at),
    ];
    return DeletionLosses(
      links: drawn.map(labelOf).toSet().sorted(),
      formulas: formulas.toSet().sorted(),
      uses: usesToLookAt(after),
    );
  }

  /// What a person reads for where the formula at [location] is: the link it is
  /// on, else the field of its resource.
  String _placeOf(skir.ValueLocation location) {
    for (final link in storedLinksFrom(location.resource)) {
      if (link.holds(location)) return labelOf(link);
    }
    final field = location.path.segments.firstOrNull;
    return [
      nameOf(location.resource),
      if (field case skir.PathSegment_fieldWrapper(:final value))
        value.name.titleCase(),
    ].join(", ");
  }
}

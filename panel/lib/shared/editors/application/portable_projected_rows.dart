import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// The rows of one published collection that a creator can choose and its
/// search input keeps.
abstract interface class PortableProjectedRows
    implements PortableFoundResources {
  /// Finds the rows whose resource matches [text]; an empty text finds all of
  /// them. The restriction of the search input reads [bindings].
  void search(
    String text,
    Map<skir.ExpressionBindingId, PortableExpressionBinding> bindings,
  );

  /// The rows of [found] as the working document has them now, without those it
  /// no longer has.
  PortableCollectionProjection project(Iterable<skir.ResourceId> found);

  /// Asks the Realm once more for the row identified by [key], as the
  /// restriction of the search input keeps it with [bindings]. Returns it as
  /// the working document has it now, or null when it can no longer be chosen.
  /// Fails when the Realm cannot tell.
  Future<PortableCollectionRowProjection?> confirm(
    skir.DataValue key,
    Map<skir.ExpressionBindingId, PortableExpressionBinding> bindings,
  );
}

/// A host whose search inputs can choose from the collections a presentation
/// publishes.
abstract interface class PortableProjectedRowsHost {
  /// Opens the rows of the collection [sourceId] that [material] publishes and
  /// [where] keeps. Null when no Realm can be asked. The caller disposes them.
  PortableProjectedRows? openProjectedRows(
    String sourceId, {
    required skir.PresentationMaterial material,
    required skir.ExpressionNode? where,
  });
}

extension PublishedCollections on skir.PresentationMaterial {
  /// The collection [sourceId] as this presentation publishes it, which is how
  /// the Realm finds it.
  skir.PublishedCollection collectionNamed(String sourceId) =>
      skir.PublishedCollection(
        provider: provider,
        role: role,
        subject: subject,
        sourceId: sourceId,
      );
}

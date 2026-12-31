import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// What each published type reads as. A published type never changes, and a look
/// reads its declaration again for every name, colour and icon.
final _declared = Expando<skir.DataValue>();

/// The panel's catalog operations, reading published declarations as their
/// framework read models.
final class PanelCatalogKernel implements skir.CatalogKernel {
  const PanelCatalogKernel();

  @override
  skir.PortableMaybe<skir.DataValue> declaration(
    skir.DataValue selection,
    skir.PortableResources resources,
  ) {
    final skir.TypeSelection decoded;
    try {
      decoded = canonicalReadModels.decodeTypeSelection(selection);
    } on FormatException catch (error) {
      throw skir.PortableOperationFailure(
        skir.PortableFailures.illTypedArgument,
        error.message,
      );
    }
    final published = resources.declaration(decoded.definition);
    if (published == null) return const skir.PortableMaybeMissing([]);
    return skir.PortableMaybeValue(
      _declared[published] ??= canonicalReadModels.project(
        published,
        skir.PublishedType.serializer.typeDescriptor,
        const [],
        () {},
        (_) {},
      ),
    );
  }
}

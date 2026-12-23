import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// The candidates of one operation input field, read as the collection the
/// Realm makes of what the operation accepts for its selection.
final class RealmOperationCandidates extends RealmCollectionReader
    implements PortableCandidates {
  RealmOperationCandidates({
    required super.editing,
    required super.read,
    required this.definition,
    required skir.OperationInvocation invocation,
  }) : super(
         source: skir.CollectionReadSource.createOperationCandidates(
           capability: definition.capabilityId,
           invocation: invocation,
         ),
       );

  /// The candidate search the catalog publishes for the field.
  final skir.SearchCapabilityDefinition definition;

  @override
  skir.DataValue? rowOf(skir.ResourceId candidate) {
    final document = editing.document;
    final record = document.resource(candidate);
    final type = switch (definition.resultType) {
      skir.TypeUse_namedWrapper(:final value) => value,
      _ => null,
    };
    if (record == null || type == null) return null;
    skir.FieldValue field(String name, String value) => skir.FieldValue(
      name: name,
      value: skir.DataValue.wrapStringValue(value),
    );
    return skir.DataValue.createNamed(
      actualType: type,
      payload: skir.DataValue.createRecord(
        fields: [
          field("id", candidate.value),
          field("label", document.catalog.appearanceOf(record).label),
        ],
      ),
    );
  }
}

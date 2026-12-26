import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// The rows of a published collection, which the Realm restricts, searches and
/// orders before it answers a range.
final class RealmProjectedRows extends RealmCollectionReader
    implements PortableProjectedRows {
  RealmProjectedRows({
    required super.editing,
    required super.read,
    required this.collection,
    required this.where,
    required this.given,
    required this._project,
  }) : super(source: _projected(collection, null));

  final skir.PublishedCollection collection;

  /// The restriction of the search input, as its presentation publishes it.
  final skir.ExpressionNode? where;

  /// The bindings the Realm fills in for each row, which no caller sends.
  final Set<skir.ExpressionBindingId> given;

  /// Projects the rows of the given resources, or all rows without them.
  final PortableCollectionProjection Function(Set<skir.ResourceId>? among)
  _project;

  @override
  void search(
    String text, [
    Map<skir.ExpressionBindingId, PortableExpressionBinding> bindings =
        const {},
  ]) => searchIn(_projected(collection, _filter(bindings)), text);

  /// The restriction with the inputs it reads from [bindings]. An authored
  /// input goes as its location, so the Realm reads it with the unsaved edits.
  /// An input nobody binds is left out, which the Realm refuses by name.
  skir.CollectionFilter? _filter(
    Map<skir.ExpressionBindingId, PortableExpressionBinding> bindings,
  ) => switch (where) {
    final where? => skir.CollectionFilter(
      where: where,
      inputs: [
        for (final id in where.inputs.toSet().difference(given))
          if (bindings[id] case final binding?)
            skir.CollectionFilterInput(
              binding: id,
              value: switch (binding.location) {
                final location? => skir.CollectionFilterValue.wrapLocation(
                  location,
                ),
                null => skir.CollectionFilterValue.wrapValue(binding.value),
              },
            ),
      ],
    ),
    null => null,
  };

  @override
  PortableCollectionProjection project(Iterable<skir.ResourceId> found) =>
      _project(found.toSet());

  @override
  Future<PortableCollectionRowProjection?> confirm(
    skir.DataValue key,
    Map<skir.ExpressionBindingId, PortableExpressionBinding> bindings,
  ) async {
    final canonicalKey = canonicalAuthoredValue(key);
    PortableCollectionRowProjection? choosable(Set<skir.ResourceId>? among) =>
        _project(among).rows.firstWhereOrNull(
          (row) => row.selectable && row.canonicalKey == canonicalKey,
        );
    // A choice from history need not be among the rows found now.
    final row = choosable(found.toSet()) ?? choosable(null);
    if (row == null) return null;
    final source = _projected(collection, _filter(bindings));
    if (!await offers(source, row.resource)) return null;
    // The answer is about the current document, which an edit may have changed
    // since the row was looked up.
    return choosable({row.resource});
  }
}

skir.CollectionReadSource _projected(
  skir.PublishedCollection collection,
  skir.CollectionFilter? filter,
) => skir.CollectionReadSource.createProjected(
  collection: collection,
  filter: filter,
);

extension on skir.ExpressionNode {
  /// Every binding this expression reads, once per place that reads it.
  Iterable<skir.ExpressionBindingId> get inputs => switch (this) {
    skir.ExpressionNode_inputWrapper(:final value) => [value.binding],
    skir.ExpressionNode_fieldWrapper(:final value) => value.source.inputs,
    skir.ExpressionNode_andWrapper(:final value) =>
      value.left.inputs.followedBy(value.right.inputs),
    skir.ExpressionNode_orWrapper(:final value) => value.left.inputs.followedBy(
      value.right.inputs,
    ),
    skir.ExpressionNode_conditionalWrapper(:final value) => [
      ...value.test.inputs,
      ...value.then.inputs,
      ...value.otherwise.inputs,
    ],
    skir.ExpressionNode_orElseWrapper(:final value) =>
      value.value.inputs.followedBy(value.fallback.inputs),
    skir.ExpressionNode_callWrapper(:final value) => value.arguments.expand(
      (argument) => argument.inputs,
    ),
    skir.ExpressionNode_lambdaWrapper(:final value) => value.body.inputs,
    skir.ExpressionNode_literalWrapper() ||
    skir.ExpressionNode_localWrapper() ||
    // A place reads nothing, and Realm evaluates no filter that names one.
    skir.ExpressionNode_boundPathWrapper() ||
    skir.ExpressionNode_unknown() => const [],
  };
}

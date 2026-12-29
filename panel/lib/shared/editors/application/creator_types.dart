import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;

/// The types that resources of a Realm hold, which no catalog knows.
final class CreatorTypes {
  const CreatorTypes({required this.nameOf, this.offered});

  /// What a creator calls a resource.
  final String Function(skir.ResourceId resource) nameOf;

  /// Asks for the types that can be chosen here, or null where nobody can tell.
  final Future<List<skir.TypeUse>> Function()? offered;
}

/// A presentation host that knows the types its creators made.
abstract interface class PortableCreatorTypesHost {
  /// The types for the field at [at].
  CreatorTypes creatorTypes(skir.ValueLocation at);
}

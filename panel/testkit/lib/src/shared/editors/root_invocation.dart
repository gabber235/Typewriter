import "package:typewriter_panel/typewriter_panel.dart";

extension PortablePresentationRootInvocation on PortablePresentationHost {
  /// The context an expression at the root of this host evaluates in.
  PortableInvocationContext get rootInvocation {
    final observation = document;
    return PortableInvocationContext(
      bindings: {
        for (final entry in observation.bindings.entries)
          entry.key: PortableExpressionBinding(
            value: entry.value.value,
            location: entry.value.location,
            schema: entry.value.schema,
          ),
      },
      catalogGeneration: observation.catalog.snapshot.generation,
      queries: observation.queries,
      resourceDiagnostics: observation.resourceDiagnostics,
    );
  }
}

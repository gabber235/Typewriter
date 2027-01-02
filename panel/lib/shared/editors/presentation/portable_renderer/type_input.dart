part of "../portable_presentation_renderer.dart";

extension _PortableTypeInputRendering on PortablePresentationNodeRenderer {
  /// A field that holds a type. A person searches for the type, since the
  /// value has no text to write.
  Widget _renderTypeInput(
    BuildContext context,
    skir.TypeControl input,
    PortablePresentationScope childScope,
  ) {
    final catalog = childScope.catalog;
    final creatorTypes = _creatorTypes(childScope, input.control.binding);
    final chosen = switch (childScope
        .read(input.control.binding)
        ?.authoredPayload) {
      skir.DataValue_typeUseWrapper(:final value) => value,
      _ => null,
    };
    return _controlFrame(
      input.control,
      childScope,
      catalog == null
          ? _diagnostic("The types of this server are not there yet.")
          : TypeUseField(
              key: ValueKey("${node.nodeId}.type"),
              label:
                  childScope.associationFor(input.control).semanticLabel ??
                  "Type",
              selected: chosen,
              placeholder: "Choose a type",
              catalog: catalog,
              creatorTypes: creatorTypes,
              onChosen: !childScope.enabled || childScope.readOnly
                  ? null
                  : (type) => childScope.writePayload(
                      input.control.binding,
                      skir.DataValue.wrapTypeUse(type),
                    ),
            ),
    );
  }

  /// The types creators made for the field at [reference], or null where this
  /// presentation cannot tell.
  CreatorTypes? _creatorTypes(
    PortablePresentationScope scope,
    skir.BindingRef reference,
  ) {
    if ((scope.host, scope.location(reference)) case (
      final PortableCreatorTypesHost host,
      final at?,
    )) {
      return CreatorTypes(
        nameOf: (resource) => scope.answer((
          #creatorName,
          resource,
        ), () => host.creatorTypes(at).nameOf(resource)),
        offered: host.creatorTypes(at).offered,
      );
    }
    return null;
  }
}

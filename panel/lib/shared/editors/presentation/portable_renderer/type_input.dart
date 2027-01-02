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
      ChoiceWell(
        key: ValueKey("${node.nodeId}.type"),
        icon: const Icon(Icons.category_outlined),
        label: "Type",
        value: chosen == null
            ? null
            : catalog?.typeUseName(chosen, nameOf: creatorTypes?.nameOf) ??
                  "Unknown type",
        placeholder: "Choose a type",
        onPressed: catalog == null || !childScope.enabled || childScope.readOnly
            ? null
            : () async {
                final type = await showTypeUsePicker(
                  context,
                  title: "Choose a type",
                  catalog: catalog,
                  creatorTypes: creatorTypes,
                );
                if (type == null || !context.mounted) return;
                childScope.writePayload(
                  input.control.binding,
                  skir.DataValue.wrapTypeUse(type),
                );
              },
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

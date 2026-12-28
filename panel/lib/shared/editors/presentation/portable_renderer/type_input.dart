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
    final chosen = switch (childScope
        .read(input.control.binding)
        ?.authoredPayload) {
      skir.DataValue_typeUseWrapper(:final value) => value,
      _ => null,
    };
    return _controlFrame(
      input.control,
      childScope,
      OutlinedButton.icon(
        key: ValueKey("${node.nodeId}.type"),
        icon: const Icon(Icons.category_outlined),
        label: Align(
          alignment: AlignmentDirectional.centerStart,
          child: Text(switch (chosen) {
            final type? => catalog?.typeUseName(type) ?? "Unknown type",
            null => "Choose a type",
          }),
        ),
        onPressed: catalog == null || !childScope.enabled || childScope.readOnly
            ? null
            : () async {
                final type = await showTypeUsePicker(
                  context,
                  title: "Choose a type",
                  catalog: catalog,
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
}

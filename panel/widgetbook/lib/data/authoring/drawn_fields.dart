import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// Knows which fields the forms of the panel show, from the layouts in a
/// catalog alone.
///
/// A layout can leave a field out, such as what a page holds, which stands on
/// the page itself. A field that shows only after another choice does not count
/// either, since nobody would see it at first.
final class DrawnFields {
  DrawnFields(this.catalog);

  final CheckedEditorCatalog catalog;
  final _known = <skir.TypeSelection, Set<String>>{};

  /// The names of the fields the form of a [type] always shows.
  Set<String> of(skir.TypeSelection type) => _known[type] ??= _of(type);

  bool _isResource(skir.TypeSelection type) =>
      catalog.isRealmRoot(type) ||
      catalog.isRealmSection(type) ||
      catalog.published(type.definition)?.searchKey != null;

  Set<String> _of(skir.TypeSelection type) {
    final all = {for (final field in catalog.fields(type)) field.template.key};
    final own = catalog.selectPresentation(
      type,
      skir.PresentationRole.inspector,
    );
    if (own is! SelectedEditorPresentation) {
      // A value without a layout gets a form with every field. A resource
      // without one, such as a section, has no form at all.
      return _isResource(type) ? const {} : all;
    }

    final form = _Form(catalog, type);
    var material = own.material;
    var below = own.descriptor.target;
    // Each layout may leave the rest to that of a less specific type.
    while (form.read(material)) {
      final next = catalog.nextInspectorLayout(actualOwner: type, below: below);
      if (next is! SelectedEditorInspectorLayout) {
        return form.shown.union(all.difference(form.claimed));
      }
      material = next.material;
      below = next.descriptor.target;
    }
    return form.shown;
  }
}

/// What the layouts of one form do with the fields of its type.
final class _Form {
  _Form(this.catalog, this.type);

  final CheckedEditorCatalog catalog;
  final skir.TypeSelection type;
  final shown = <String>{};

  /// What a layout already decided on, shown or not.
  final claimed = <String>{};

  /// Goes through the layout of [material], and tells whether it leaves the
  /// fields it does not mention to others.
  bool read(skir.PresentationMaterial material) {
    final before = {...claimed};
    var leavesRest = false;

    void visit(skir.PresentationNode node, {required bool certain}) {
      if (node.boundControl?.binding case final binding?
          when binding.bindingId == configuredValueBindingId) {
        if (binding.path.segments.firstOrNull
            case skir.PathSegment_fieldWrapper(:final value)) {
          claimed.add(value.name);
          if (certain && !before.contains(value.name)) shown.add(value.name);
        }
      }
      switch (node.element) {
        case skir.PresentationElement_conditionalWrapper():
          for (final child in node.nestedPresentationNodes) {
            visit(child, certain: false);
          }
          return;
        case skir.PresentationElement_partWrapper(:final value):
          final part = catalog.partPresentation(
            type,
            value.key,
            skir.PresentationRole.inspector,
            local: value.body == null
                ? null
                : EditorPartDeclaration(material: material, body: value.body!),
          );
          if (part is SelectedEditorPartPresentation) {
            visit(part.body, certain: certain);
            claimed.addAll(part.fallbackFields);
          }
          return;
        case skir.PresentationElement_remainingFieldsWrapper(:final value):
          leavesRest = true;
          for (final pattern in value.excluded) {
            if (pattern.segments.singleOrNull
                case skir.FieldPatternSegment_fieldWrapper(:final value)) {
              claimed.add(value.name);
            }
          }
          for (final key in value.excludedParts) {
            final part = catalog.partPresentation(
              type,
              key,
              skir.PresentationRole.inspector,
            );
            if (part is SelectedEditorPartPresentation) {
              claimed.addAll(part.fallbackFields);
            }
          }
        default:
      }
      for (final child in node.nestedPresentationNodes) {
        visit(child, certain: certain);
      }
    }

    visit(material.layout, certain: true);
    return leavesRest;
  }
}

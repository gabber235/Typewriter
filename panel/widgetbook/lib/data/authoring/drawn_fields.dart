import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:widgetbook_workspace/data/authoring/catalog_facts.dart";

/// Knows which fields and layouts the forms of the panel show, from the layouts
/// in a catalog alone.
///
/// A layout can leave a field out, such as what a page holds, which stands on
/// the page itself. A field that shows only after another choice does not count
/// either, since nobody would see it at first.
final class DrawnFields {
  DrawnFields(this.catalog);

  final CheckedEditorCatalog catalog;
  final _known = <skir.TypeSelection, DrawnForm>{};
  final _inspectors = <skir.TypeSelection, skir.PresentationMaterial?>{};

  /// The names of the fields the form of a [type] always shows.
  Set<String> of(skir.TypeSelection type) => _formOf(type).fields;

  /// The field of a [type] whose items the panel lists itself, each by its
  /// value alone, or null when it does so with none. The layout only leaves
  /// room for them.
  String? listedByPanel(skir.TypeSelection type) {
    final rooms = _formOf(type).rooms;
    if (rooms.contains(linkInputsSlot)) {
      return catalog.snapshot.chainInputs.links
          .firstWhereOrNull((it) => it.definition == type.definition)
          ?.field;
    }
    return rooms.contains(overrideTargetSlot) ? "keys" : null;
  }

  DrawnForm _formOf(skir.TypeSelection type) => _known[type] ??= _of(type);

  DrawnForm _of(skir.TypeSelection type) {
    final own = inspectorOf(type);
    if (own != null) return drawnBy(own, type);
    // A value without a layout gets a form with every field. A resource without
    // one, such as a section, has no form at all.
    return DrawnForm._(
      fields: catalog.isResource(type)
          ? const {}
          : {for (final field in catalog.fields(type)) field.template.key},
    );
  }

  /// The layout the panel picks for the form of a [type].
  skir.PresentationMaterial? inspectorOf(skir.TypeSelection type) =>
      _inspectors.putIfAbsent(
        type,
        () => switch (catalog.selectPresentation(
          type,
          skir.PresentationRole.inspector,
        )) {
          SelectedEditorPresentation(:final material) => material,
          _ => null,
        },
      );

  /// What the layout of [material] makes of a value of [type], which is of the
  /// kind [actual] where [type] has kinds.
  DrawnForm drawnBy(
    skir.PresentationMaterial material,
    skir.TypeSelection type, {
    skir.TypeSelection? actual,
  }) => _drawn.putIfAbsent((
    material.provider,
    type,
    actual,
  ), () => _drawnBy(material, type, actual));
  final _drawn =
      <
        (skir.PresentationId, skir.TypeSelection, skir.TypeSelection?),
        DrawnForm
      >{};

  DrawnForm _drawnBy(
    skir.PresentationMaterial material,
    skir.TypeSelection type,
    skir.TypeSelection? actual,
  ) {
    final all = {for (final field in catalog.fields(type)) field.template.key};
    final form = _Form(catalog, type, actual ?? type);
    final layouts = [material];
    // Each layout may leave the rest to that of a less specific type.
    while (form.read(layouts.last)) {
      final next = catalog.nextInspectorLayout(
        actualOwner: type,
        below: catalog.snapshot.presentations
            .firstWhere((it) => it.id == layouts.last.provider)
            .target,
      );
      if (next is! SelectedEditorInspectorLayout) {
        form.shown.addAll(all.difference(form.claimed));
        break;
      }
      layouts.add(next.material);
    }
    return DrawnForm._(
      fields: form.shown,
      rooms: form.rooms,
      layouts: layouts,
      inside: form.inside,
      handsOn: form.handsOn,
    );
  }
}

/// What one form shows of a value.
final class DrawnForm {
  const DrawnForm._({
    required this.fields,
    this.rooms = const {},
    this.layouts = const [],
    this.inside = const [],
    this.handsOn = false,
  });

  final Set<String> fields;

  /// The rooms it leaves for what the panel itself puts there.
  final Set<String> rooms;

  /// The layouts it is made of, the most specific first.
  final List<skir.PresentationMaterial> layouts;

  /// The layouts it asks for by name inside its own.
  final List<LayoutInside> inside;

  /// Whether it leaves the value to the layout of its own kind.
  final bool handsOn;
}

/// A layout that another one uses for the value at [path] of its own value.
typedef LayoutInside = ({
  List<skir.PathSegment> path,
  skir.PresentationId layout,

  /// The only kind of value it is for, or null when it is for any.
  skir.TypeDefinitionId? kind,
});

/// What the layouts of one form do with the fields of its type.
final class _Form {
  _Form(this.catalog, this.type, this.actual);

  final CheckedEditorCatalog catalog;
  final skir.TypeSelection type;

  /// The kind of [type] its value is.
  final skir.TypeSelection actual;
  final shown = <String>{};
  final rooms = <String>{};
  final inside = <LayoutInside>[];
  bool handsOn = false;

  /// What a layout already decided on, shown or not.
  final claimed = <String>{};

  /// The names a layout gives to values inside its own, by where those are.
  final _named = <skir.ExpressionBindingId, List<skir.PathSegment>>{
    configuredValueBindingId: const [],
  };

  /// Where [binding] is inside the value of the form, or null for what is no
  /// part of it, such as what a search finds.
  List<skir.PathSegment>? _pathOf(skir.BindingRef? binding) =>
      switch (_named[binding?.bindingId]) {
        final start? => [...start, ...binding!.path.segments],
        null => null,
      };

  /// Goes through the layout of [material], and tells whether it leaves the
  /// fields it does not mention to others.
  bool read(skir.PresentationMaterial material) {
    final before = {...claimed};
    var leavesRest = false;

    void visit(skir.PresentationNode node, {required bool certain}) {
      final path = _pathOf(node.boundControl?.binding);
      if (path?.firstOrNull case skir.PathSegment_fieldWrapper(:final value)) {
        claimed.add(value.name);
        if (certain && !before.contains(value.name)) shown.add(value.name);
      }
      if (certain) _layoutsIn(node);
      switch (node.element) {
        case skir.PresentationElement_conditionalWrapper():
          for (final child in node.nestedPresentationNodes) {
            visit(child, certain: false);
          }
          return;
        // Its choices are about the value it is bound to.
        case skir.PresentationElement_polymorphicInputWrapper()
            when path == null || path.isNotEmpty:
          return;
        case skir.PresentationElement_polymorphicInputWrapper(:final value):
          for (final option in value.concreteTypes) {
            if (option.presentation case final child?) {
              visit(
                child,
                certain: certain && _definitionOf(option) == actual.definition,
              );
            }
          }
          return;
        case skir.PresentationElement_scopedBindingWrapper(:final value):
          if (_pathOf(value.binding) case final path?) {
            _named[value.scopeBinding.id] = path;
          }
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

  static skir.TypeDefinitionId? _definitionOf(
    skir.ConcreteTypePresentation option,
  ) => switch (option.concreteType) {
    skir.TypeUse_namedWrapper(:final value) => value.definition,
    _ => null,
  };

  /// Notes what [node] itself leaves to other layouts.
  void _layoutsIn(skir.PresentationNode node) {
    switch (node.element) {
      case skir.PresentationElement_slotWrapper(:final value):
        rooms.add(value.slotId);
      case skir.PresentationElement_invocationWrapper(:final value):
        _inside(value, const []);
      case skir.PresentationElement_defaultPresentationWrapper(:final value):
        final path = _pathOf(value.control.binding);
        if (path == null) return;
        if (value.presentationId case final layout?) {
          inside.add((path: path, layout: layout, kind: null));
        } else if (path.isEmpty) {
          handsOn = true;
        }
      case skir.PresentationElement_polymorphicInputWrapper(:final value):
        final path = _pathOf(value.control.binding);
        if (path == null) return;
        // Without choices of its own it offers every kind as that shows itself.
        if (value.concreteTypes.isEmpty && path.isEmpty) handsOn = true;
        for (final option in value.concreteTypes) {
          final child = option.presentation?.element;
          if (child is skir.PresentationElement_invocationWrapper &&
              (path.isNotEmpty || _definitionOf(option) != actual.definition)) {
            _inside(child.value, path, kind: _definitionOf(option));
          }
        }
      default:
    }
  }

  void _inside(
    skir.PresentationInvocation invocation,
    List<skir.PathSegment> path, {
    skir.TypeDefinitionId? kind,
  }) {
    // Without an argument it is about the same value.
    final about = invocation.arguments.isEmpty
        ? const <skir.PathSegment>[]
        : _pathOf(invocation.arguments.first.binding);
    if (about == null) return;
    inside.add((
      path: [...path, ...about],
      layout: invocation.presentationId,
      kind: kind,
    ));
  }
}

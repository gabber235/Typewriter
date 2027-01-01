import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

extension ResourceTypes on CheckedEditorCatalog {
  /// Whether a [type] stands on its own in a Realm, such as a page or a section,
  /// instead of only being a value inside something else.
  bool isResource(skir.TypeSelection type) {
    // The root is nothing more than a resource.
    final kinds = {
      for (final parent in published(snapshot.realmRoot)!.definition.parents)
        parent.definition,
    };
    return type.definition == snapshot.realmRoot ||
        kinds.contains(type.definition) ||
        nominalDefinitions(type).any(kinds.contains);
  }
}

/// What a catalog tells about its parts in words, for all that has no
/// description or no name of its own.
final class CatalogFacts {
  CatalogFacts(this.document);

  final AuthoringDocument document;
  CheckedEditorCatalog get catalog => document.catalog;

  /// The name of the type [id]. The two ends of a link are called after what
  /// they are to each other, such as "Target", so those tell the link too:
  /// "Target of deadline links".
  String nameOf(skir.TypeDefinitionId id) {
    final name = catalog.typeDefinitionName(id);
    if (id.typeId case skir.TypeId_qualifiedWrapper(:final value)
        when value.namespace == "relation") {
      final declared = value.name.split(".");
      if (declared.length > 1) {
        final link = declared[declared.length - 2].sentenceCase();
        return "$name of ${link.toLowerCase()}";
      }
    }
    return name;
  }

  /// The name of what [material] presents. Several of one type in one place are
  /// called after the Kotlin code that declares them.
  String lookNameOf(skir.PresentationMaterial material) {
    final same = _looks[(material.role, material.target)]!;
    final target = _targetOf(material);
    final name = target == null ? null : catalog.typeDefinitionName(target);
    if (name != null && same.length == 1) return name;
    final functions = {for (final it in same) _Declared.of(it).function};
    final declared = _Declared.of(material);
    final own =
        (functions.length == same.length ? declared.function : declared.holder)
            .sentenceCase();
    return name == null || own.toLowerCase().contains(name.toLowerCase())
        ? own
        : "$name: $own";
  }

  late final _looks = groupBy(
    catalog.snapshot.presentationMaterials,
    (it) => (it.role, it.target),
  );

  static skir.TypeDefinitionId? _targetOf(skir.PresentationMaterial material) =>
      switch (material.target) {
        skir.PresentationTarget_namedWrapper(:final value) => value.definition,
        _ => null,
      };

  /// Where the layout of [material] is declared, such as "page in PageLayouts".
  String declaredIn(skir.PresentationMaterial material) {
    final declared = _Declared.of(material);
    return declared.holder.isEmpty
        ? declared.function
        : "${declared.function} in ${declared.holder}";
  }

  /// What the declaration of [type] says it is for, or else what it is made of.
  String about(skir.PublishedType type) {
    final said = type.display.description.trim();
    if (said.isNotEmpty) return said;
    return switch (type.definition.representation) {
      skir.RepresentationTemplate_linkWrapper(:final value) => _aboutLink(
        value,
      ),
      skir.RepresentationTemplate_sequenceWrapper(:final value) =>
        "A ${value.kind == skir.CollectionKind.set_ ? "set" : "list"} of "
            "${_nameOfTemplate(value.item)}.",
      skir.RepresentationTemplate_mappingWrapper(:final value) =>
        "Gives each ${_nameOfTemplate(value.key)} a "
            "${_nameOfTemplate(value.value)}.",
      skir.RepresentationTemplate_scalarWrapper(:final value) =>
        "Holds ${_nameOfScalar(value.kind)}.",
      skir.RepresentationTemplate_recordWrapper(:final value) => _aboutRecord(
        type,
        value,
      ),
      _ => "",
    };
  }

  String _aboutLink(skir.LinkRepresentationTemplate link) {
    final to = switch (link.target) {
      skir.ResourceMatchTemplate_definitionWrapper(:final value) =>
        catalog.typeDefinitionName(value),
      skir.ResourceMatchTemplate_typeWrapper(
        value: skir.TypeTemplate_namedWrapper(:final value),
      ) =>
        catalog.typeDefinitionName(value.definition),
      // Its field says what it leads to.
      _ => null,
    };
    final holders = {
      for (final binding in catalog.snapshot.endpointBindings)
        if (binding.endpoint == link.endpoint)
          catalog.typeDefinitionName(binding.containingResource.definition),
    };
    return [
      if (to == null) "One end of a link." else "A link that leads to: $to.",
      if (holders.isNotEmpty) "In the fields of ${_some(holders)}.",
    ].join(" ");
  }

  String _aboutRecord(
    skir.PublishedType type,
    skir.RecordRepresentationTemplate record,
  ) {
    final id = type.definition.id;
    final parent = type.definition.parents.firstOrNull;
    final kinds = record.form == skir.RecordForm.concrete
        ? const <String>[]
        : [
            for (final other in catalog.snapshot.types)
              if (other.definition.parents.any((it) => it.definition == id))
                catalog.typeDefinitionName(other.definition.id),
          ];
    final fields = [
      for (final field in type.effectiveFields) field.key.sentenceCase(),
    ];
    return [
      if (parent != null)
        "A kind of ${catalog.typeDefinitionName(parent.definition)}.",
      if (kinds.isNotEmpty) "Its kinds: ${_some(kinds)}.",
      if (fields.isNotEmpty) "Its fields: ${_some(fields)}.",
      if (kinds.isEmpty && fields.isEmpty) "It has no fields.",
    ].join(" ");
  }

  /// The first few of [names], and how many more there are.
  static String _some(Iterable<String> names) {
    const most = 4;
    final more = names.length - most;
    return [
      names.take(most).join(", "),
      if (more > 0) "and $more more",
    ].join(" ");
  }

  String _nameOfTemplate(skir.TypeTemplate type) => switch (type) {
    skir.TypeTemplate_namedWrapper(:final value) => catalog.typeDefinitionName(
      value.definition,
    ),
    skir.TypeTemplate_nullableWrapper(:final value) => _nameOfTemplate(
      value.value,
    ),
    skir.TypeTemplate_scalarWrapper(:final value) => _nameOfScalar(value),
    _ => "value",
  };

  static String _nameOfScalar(skir.ScalarKind kind) => switch (kind) {
    skir.ScalarKind.boolean => "yes or no",
    skir.ScalarKind.text => "text",
    skir.ScalarKind.bytes => "bytes",
    skir.ScalarKind_integerWrapper() => "a whole number",
    skir.ScalarKind_floatWrapper() || skir.ScalarKind.decimal => "a number",
    skir.ScalarKind.timestamp => "a moment in time",
    skir.ScalarKind.duration => "a duration",
    _ => "nothing of its own",
  };

  /// The field at [location] in words, such as "Section of Configuration set".
  String placeName(skir.ValueLocation location) {
    final fields = [
      for (final segment in location.path.segments)
        if (segment case skir.PathSegment_fieldWrapper(:final value))
          value.name.sentenceCase(),
    ];
    final owner = catalog.typeDefinitionName(
      document.resource(location.resource)!.configuration.definition,
    );
    return "The field ${fields.join(", ")} of $owner";
  }

  /// Why the panel shows what is at [location] on no page.
  String pageless(skir.ValueLocation location) {
    final resource = location.resource;
    final holder = catalog.typeDefinitionName(
      document.resource(resource)!.configuration.definition,
    );
    return location.path.segments.isEmpty
        ? _pageless(resource, "It")
        : "${placeName(location)} holds it. ${_pageless(resource, holder)}";
  }

  String _pageless(skir.ResourceId resource, String subject) {
    final target = document.open(resource);
    if (target is! ResourceTarget) {
      final [..., section, _] = [
        resource,
        ...document.relations.ownerPath(resource).owners,
      ];
      if (section == resource) {
        return "$subject is a part of the Realm that has no page, so the sidebar "
            "leaves it out and there is no place to look at it.";
      }
      final name = catalog.typeDefinitionName(
        document.resource(section)!.configuration.definition,
      );
      return "$subject belongs to $name, a part of the Realm that has no page, so "
          "there is no place to look at it.";
    }
    final name = catalog.typeDefinitionName(
      document.resource(target.routed)!.configuration.definition,
    );
    return "$subject belongs to a $name. That opens as one form, and the panel shows "
        "nothing beside it for what belongs to it.";
  }
}

/// The Kotlin function that declares a presentation, and the class or file it
/// is in.
final class _Declared {
  const _Declared(this.holder, this.function);

  factory _Declared.of(skir.PresentationMaterial material) {
    final name = material.provider.name;
    // The API makes the picker of a value that servers report. Its name holds
    // the whole type it is for.
    if (name.startsWith("reported ")) {
      return const _Declared("ReportedPickers", "picker");
    }
    final match = RegExp(r"(\w+)/(\w+)$").firstMatch(name);
    return match == null
        ? _Declared("", name)
        : _Declared(match[1]!, match[2]!);
  }

  final String holder;
  final String function;
}

part of "../portable_presentation_renderer.dart";

Future<void> _chooseLink({
  required BuildContext context,
  required PortablePresentationScope scope,
  required skir.LinkControl control,
  required skir.ValueLocation location,
}) async {
  final linkHost = switch (scope.host) {
    final PortableLinkHost value => value,
    _ => null,
  };
  if (linkHost == null) return;
  final style = _controlStyle(context, scope, control.inputAppearance);
  final selected = await showPalette<_AuthoredLinkChoice>(
    context,
    PaletteRequest(
      contributionBuilder: (_) {
        final source = _LinkTargetSearchSource(
          scope: scope,
          host: linkHost,
          control: control,
          location: location,
        );
        return SearchContribution(
          session: SearchSession(
            source: source,
            interaction: SearchInteraction(
              activation: SearchActivation.custom(
                dependencies: const [],
                evaluate: (_, result) =>
                    switch ((result.payload as _AuthoredLinkChoice)
                        .disabledReason) {
                      final reason? => SearchActivationState.disabled(reason),
                      null => const SearchActivationState.enabled(),
                    },
                activate: (_, result) async => switch (await source.confirm(
                  result.payload as _AuthoredLinkChoice,
                )) {
                  final choice? => SearchActivationResult.complete(choice),
                  null => const SearchActivationResult.keepOpen(),
                },
              ),
              selectionMode: SearchSelectionMode.single,
            ),
          ),
        );
      },
      hint:
          _entryPlaceholder(control.inputContent, scope) ??
          "Search what to link",
      fieldStyle: PaletteFieldStyle(
        look: style.look,
        defaultIcon: control.inputContent?.leading != skir.InputAdornment.none,
      ),
      rowRenderers: {
        referencePickerResultType.rowRendererId: (row) =>
            _buildAuthoredLinkChoiceResult(row, scope: scope),
      },
    ),
    surface: SearchSurfaceStyle(
      constraints: _popupConstraints(scope, control.popup),
      shape: _popupShape(context, scope, control.popup),
      fill: control.popup?.fill == null
          ? null
          : PresentationValueEnvironment.of(context)
                .resolve(control.popup!.fill!, scope),
      padding: control.popup?.padding == null
          ? null
          : _presentationInsets(control.popup!.padding),
    ),
  );
  if (selected == null || !context.mounted) return;
  await _connectLink(
    scope: scope,
    host: linkHost,
    reference: control.control.binding,
    plan: selected.plan,
    target: selected.target,
    counterpart: selected.counterpart!,
  );
}

/// Writes the planned link, and tells at [reference] how that went.
Future<void> _connectLink({
  required PortablePresentationScope scope,
  required PortableLinkHost host,
  required skir.BindingRef reference,
  required PortableLinkPlan plan,
  required PortableLinkTargetChoice target,
  required PortableLinkCounterpartRequest counterpart,
}) async {
  final address = scope.diagnosticTarget(reference);
  await scope.operations.run(
    key: PortableOperationKey.write(address),
    input: PortableDiagnosticObservation(
      target: address,
      value: scope.read(reference),
    ),
    operation: () => host.connectLink(
      plan: plan,
      target: target,
      counterpart: counterpart,
      context: scope.invocation,
    ),
  );
}

@freezed
abstract class _AuthoredLinkChoice with _$AuthoredLinkChoice {
  const factory _AuthoredLinkChoice({
    required String id,
    required PortableLinkPlan plan,
    required PortableLinkTargetChoice target,
    required String label,
    required String typeLabel,

    /// How the link is made, when that needs saying.
    required List<String> details,

    /// Everything the target lies in, or empty when its name says enough.
    required List<String> place,

    /// How the other end is written, or null when it cannot be linked.
    required PortableLinkCounterpartRequest? counterpart,
    _AuthoredCollectionRow? row,
    String? disabledReason,
  }) = __AuthoredLinkChoice;
}

/// Every target of the planned links by its name, once for each way to link it
/// that a person can tell apart. With [rows], a target needs its row there to
/// be offered.
List<_AuthoredLinkChoice> _authoredLinkChoices({
  required PortableLinkPlanReady plans,
  required PortablePresentationScope scope,
  required PortableLinkHost host,
  required Map<skir.ResourceId, _AuthoredCollectionRow>? rows,
}) {
  String nameOf(skir.ResourceId resource) =>
      scope.shownAppearanceOf(resource)?.name ?? resource.value;

  final offered = [
    for (final plan in plans.plans)
      for (final target in plan.targets)
        if (rows == null || rows.containsKey(target.resource))
          (
            // With every target in every choice, comparing or printing the
            // choices grows with the square of how many there are.
            plan: plan.copyWith(targets: [target]),
            target: target,
            name: rows?[target.resource]?.label ?? nameOf(target.resource),
          ),
  ];
  final byName = offered
      .groupListsBy((it) => it.name)
      .map(
        (name, those) =>
            MapEntry(name, {for (final it in those) it.target.resource}.length),
      );

  final choices = <_AuthoredLinkChoice>[];
  for (final (:plan, :target, :name) in offered) {
    final inlet = target.inlet;
    final place = byName[name]! > 1
        ? scope.answer((
            #placeOf,
            target.resource,
          ), () => host.placeOf(target.resource))
        : const <String>[];
    final configuration = scope.shownTypeOf(target.resource);
    final base = _AuthoredLinkChoice(
      id: [
        plan.relation.id.value,
        plan.source.id.endpoint.value,
        plan.source.id.location.resource.value,
        _pathKey(plan.source.id.location.path),
        target.resource.value,
        inlet?.value ?? "",
      ].join(":"),
      plan: plan,
      target: target,
      label: [name, if (inlet != null) nameOf(inlet)].join(", "),
      typeLabel: configuration == null
          ? ""
          : scope.catalog?.typeSelectionName(configuration) ?? "",
      details: [if (inlet != null) "Goes in through ${nameOf(inlet)}"],
      place: place,
      counterpart: null,
      row: rows?[target.resource],
      disabledReason:
          target.disabledReason ?? "There is no place in it for this link",
    );
    final ways = target.disabledReason == null
        ? plan.waysTo(target)
        : const <PortableLinkCounterpartRequest>[];
    if (ways.isEmpty) choices.add(base);
    for (final way in ways) {
      choices.add(
        base.copyWith(
          id: "${base.id}:${_wayKey(way)}",
          details: [
            ?_wayText(way, plan, nameOf, only: ways.length == 1),
            ...base.details,
          ],
          counterpart: way,
          disabledReason:
              way is PortableCreatedCounterpart && !host.canPrepareCounterpart
              ? "This needs a connection to the Realm"
              : null,
        ),
      );
    }
  }
  return choices;
}

/// Says what linking in this [way] does, or null when it is the [only] one and
/// changes nothing else.
String? _wayText(
  PortableLinkCounterpartRequest way,
  PortableLinkPlan plan,
  String Function(skir.ResourceId resource) nameOf, {
  required bool only,
}) => switch (way) {
  PortableAutomaticCounterpart() => null,
  PortableExistingCounterpart(:final occurrence)
      when !plan.isFree(occurrence) =>
    [
      "Replaces its link to ${nameOf(occurrence.target.resource)}",
      if (!only) "in its ${occurrence.id.location.path.said}",
    ].join(" "),
  _ when only => null,
  PortableExistingCounterpart(:final occurrence) =>
    "Goes in its ${occurrence.id.location.path.said}",
  PortableCollectionCounterpart(:final containing) =>
    "Goes in its ${containing.path.said}",
  PortableCreatedCounterpart(:final slot) =>
    "Starts a new ${slot.containing.path.said}",
};

String _wayKey(PortableLinkCounterpartRequest way) => switch (way) {
  PortableAutomaticCounterpart() => "automatic",
  PortableExistingCounterpart(:final occurrence) =>
    "existing:${_pathKey(occurrence.id.location.path)}",
  PortableCollectionCounterpart(:final containing) =>
    "append:${_pathKey(containing.path)}",
  PortableCreatedCounterpart(:final slot) =>
    "new:${_pathKey(slot.containing.path)}",
};

Widget _buildAuthoredLinkChoiceResult(
  SearchResultRowContext row, {
  required PortablePresentationScope scope,
}) {
  final payload = row.result.payload;
  if (payload is! _AuthoredLinkChoice) {
    return MissingSearchResultRendererRow(result: row.result);
  }
  final choice = payload;
  return Builder(
    builder: (context) {
      final described = [
        ...choice.details,
        if (choice.place.isNotEmpty) "In ${choice.place.join(" › ")}",
        ?choice.disabledReason,
      ];
      final footer = described.isEmpty
          ? null
          : SearchResultDescription(
              description: described.join(". "),
              maxLines: null,
            );
      Widget fallback(skir.ResourceAppearance? appearance, String? problem) =>
          SearchResultRow(
            row: row,
            density: SearchResultDensity.row,
            title: appearance?.name ?? choice.label,
            accent: appearance?.accentColor,
            leading: appearance == null
                ? Icon(choice.counterpart == null ? Icons.link_off : Icons.link)
                : ResourceIcon(icon: appearance.icon),
            kindLabel: choice.typeLabel,
            footer: footer,
            body: problem == null ? null : Text(problem),
          );
      Widget render(
        skir.PresentationNode node,
        PortablePresentationScope targetScope,
        skir.ResourceAppearance appearance,
      ) => PortableResultContent(
        node: node,
        appearance: appearance,
        scope: targetScope,
        row: row,
        density: SearchResultDensity.row,
        kindLabel: choice.typeLabel,
        footer: footer,
      );
      // Rows of one target differ only by how it is linked, so each row is
      // announced by its target and that way.
      return Semantics(
        container: true,
        label:
            "${choice.label}: ${[...described, choice.typeLabel].join(". ")}",
        enabled: choice.disabledReason == null,
        child: _ResourceReferenceAppearance(
          resource: choice.target.resource,
          scope: choice.row?.scope ?? scope,
          role: skir.PresentationRole.referencePickerResult,
          // What is published about where it lies is not enough to tell two of
          // one name apart, and would repeat part of the whole place.
          render: choice.place.isEmpty
              ? render
              : (_, _, appearance) => fallback(appearance, null),
          fallback: fallback,
        ),
      );
    },
  );
}

/// Tells [path] apart from every other, for an ID nobody reads.
String _pathKey(skir.ValuePath path) => path.segments
    .map(
      (segment) => switch (segment) {
        skir.PathSegment_fieldWrapper(:final value) => value.name,
        skir.PathSegment_itemWrapper(:final value) => "#${value.id.value}",
        final value when value == skir.PathSegment.mapKey => "key",
        final value when value == skir.PathSegment.mapValue => "value",
        _ => "unknown",
      },
    )
    .join("/");

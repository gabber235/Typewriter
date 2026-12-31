import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  test("concrete endpoint binding replaces the ancestor at the same path", () {
    final fixture = LinkChoicesFixture();
    final original = fixture.catalog.snapshot;
    final base = testTypeId("Node");
    final child = testTypeId("NarrowNode");
    final node = original.types.singleWhere(
      (type) => type.definition.id == base,
    );
    final ancestor = skir.NamedTypeTemplate(
      definition: base,
      arguments: const [],
    );
    final binding = original.endpointBindings.first;
    final snapshot = original.toMutable()
      ..types = [
        ...original.types,
        publishedType(
          child,
          representation: node.definition.representation,
          parents: [ancestor],
          fields: node.effectiveFields,
        ),
      ]
      ..endpointBindings = [
        ...original.endpointBindings,
        skir.EndpointBindingTemplate(
          endpoint: binding.endpoint,
          containingResource: skir.NamedTypeTemplate(
            definition: child,
            arguments: const [],
          ),
          valueOwner: child,
          relativePath: binding.relativePath,
          target: skir.ResourceMatchTemplate.wrapType(
            skir.TypeTemplate.createNamed(
              definition: testTypeId("Wrapper"),
              arguments: const [],
            ),
          ),
          containsCollection: false,
        ),
      ];
    final catalog = CheckedEditorCatalog(snapshot.toFrozen());
    final selected = catalog
        .endpointBindings(catalog.beginSelection(child))
        .where((candidate) => candidate.template.endpoint == binding.endpoint)
        .toList();
    expect(selected, hasLength(1));
    expect(selected.single.template.containingResource.definition, child);
    expect(
      catalog.fits(catalog.beginSelection(base), selected.single.target!) ==
          ResourceFit.yes,
      isFalse,
    );
  });

  test("a link to a definition offers a bound resource of that definition "
      "and no resource of another", () {
    final fixture = LinkChoicesFixture(
      sourceTarget: skir.ResourceMatchTemplate.wrapDefinition(
        testTypeId("Board"),
      ),
    );
    final plan = (fixture.draft.linkPlans(
      catalog: fixture.catalog,
      source: fixture.source,
    ) as PortableLinkPlanReady).plans.single;
    final board = plan.targets.singleWhere(
      (target) => target.resource == fixture.boundBoard,
    );
    expect(board.disabledReason, isNull);
    expect(
      plan.targets.map((target) => target.resource),
      isNot(contains(fixture.unrelatedTarget)),
    );
  });

  test("a link to a supertype offers a bound resource whose definition "
      "extends it", () {
    final fixture = LinkChoicesFixture(
      sourceTarget: skir.ResourceMatchTemplate.wrapType(
        typeTemplateOf("Supertype"),
      ),
    );
    final plan = (fixture.draft.linkPlans(
      catalog: fixture.catalog,
      source: fixture.source,
    ) as PortableLinkPlanReady).plans.single;
    final board = plan.targets.singleWhere(
      (target) => target.resource == fixture.boundBoard,
    );
    expect(board.disabledReason, isNull);
  });

  test("a link to one application of a definition does not offer a bound "
      "resource whose computed argument the panel cannot know", () {
    final fixture = LinkChoicesFixture(
      sourceTarget: skir.ResourceMatchTemplate.wrapType(
        typeTemplateOf(
          skir.NamedTypeTemplate(
            definition: testTypeId("Board"),
            arguments: [typeTemplateOf(skir.ScalarKind.text)],
          ),
        ),
      ),
    );
    final plan = (fixture.draft.linkPlans(
      catalog: fixture.catalog,
      source: fixture.source,
    ) as PortableLinkPlanReady).plans.single;
    expect(
      plan.targets.map((target) => target.resource),
      isNot(contains(fixture.boundBoard)),
    );
  });

  test("a selected abstract form supplies its own reference endpoint", () {
    final fixture = LinkChoicesFixture(abstractWrapper: true);
    final source = skir.ValueLocation(
      resource: fixture.existingTarget,
      path: fixture.nestedLinkPath,
    );
    final record = fixture.draft.resource(source.resource)!;
    expect(
      fixture.catalog.valueTypeAt(
        record.configuration,
        source.path,
        value: skir.DataValue.createRecord(fields: record.fields),
      ),
      isNotNull,
    );
    final result = fixture.draft.linkPlans(
      catalog: fixture.catalog,
      source: source,
    );
    expect(result, isA<PortableLinkPlanReady>());
    final plan = (result as PortableLinkPlanReady).plans.single;
    expect(plan.source.id.endpoint.value, "test.target");
    expect(
      plan.targets.any((target) => target.resource == fixture.source.resource),
      isTrue,
    );
  });

  test("an unselected abstract counterpart requires a form choice", () {
    final fixture = LinkChoicesFixture(abstractWrapper: true);
    final plan = (fixture.draft.linkPlans(
      catalog: fixture.catalog,
      source: fixture.source,
    ) as PortableLinkPlanReady).plans.single;
    final target = plan.targets.singleWhere(
      (target) => target.resource == fixture.emptyTarget,
    );
    expect(target.automaticCounterpart, isFalse);
    expect(target.existing, isEmpty);
    expect(target.disabledReason, contains("Wrapper"));
    expect(
      () => fixture.draft.resolveReference(
        catalog: fixture.catalog,
        plan: plan,
        target: target,
      ),
      throwsStateError,
    );
    expect(fixture.draft.links, isEmpty);
  });

  test("a selected abstract inverse retains its exact counterpart path", () {
    final fixture = LinkChoicesFixture(abstractWrapper: true);
    final plan = (fixture.draft.linkPlans(
      catalog: fixture.catalog,
      source: fixture.source,
    ) as PortableLinkPlanReady).plans.single;
    final target = plan.targets.singleWhere(
      (target) => target.resource == fixture.existingTarget,
    );
    expect(target.automaticCounterpart, isFalse);
    expect(target.existing.single.id.location.path, fixture.nestedLinkPath);
    final reference = fixture.draft.resolveReference(
      catalog: fixture.catalog,
      plan: plan,
      target: target,
      counterpart: skir.CounterpartChoice.wrapExisting(target.existing.single),
    );
    fixture.draft.applyResolvedReference(reference);
    expect(fixture.draft.links.single.secondLocation, fixture.nestedLinkPath);
    final locations = fixture.catalog
        .referenceLocations(fixture.draft.resource(fixture.existingTarget)!)
        .toList();
    expect(
      locations
          .where((location) => location.endpoint.value == "test.target")
          .single
          .path,
      fixture.nestedLinkPath,
    );
  });

  test(
    "an empty inverse collection in a selected form reserves an exact item",
    () {
      final fixture = LinkChoicesFixture(
        abstractWrapper: true,
        nestedCollection: true,
      );
      final plan = (fixture.draft.linkPlans(
        catalog: fixture.catalog,
        source: fixture.source,
      ) as PortableLinkPlanReady).plans.single;
      final target = plan.targets.singleWhere(
        (target) => target.resource == fixture.existingTarget,
      );
      expect(target.automaticCounterpart, isFalse);
      expect(target.existing, isEmpty);
      expect(target.collections.single.path, fixture.nestedLinkPath);
      final reference = fixture.draft.resolveReference(
        catalog: fixture.catalog,
        plan: plan,
        target: target,
        collection: target.collections.single,
      );
      fixture.draft.applyResolvedReference(reference);
      final opposite =
          (reference.connection.counterpart!
                  as skir.CounterpartChoice_existingWrapper)
              .value;
      expect(
        fixture.draft.links.single.secondLocation,
        opposite.id.location.path,
      );
      expect(
        opposite.id.location.path.segments.length,
        fixture.nestedLinkPath.segments.length + 1,
      );
    },
  );

  testWidgets("normal link collections use the selected concrete source form", (
    tester,
  ) async {
    final fixture = LinkChoicesFixture(
      abstractWrapper: true,
      nestedCollection: true,
    );
    final source = skir.ValueLocation(
      resource: fixture.existingTarget,
      path: fixture.nestedLinkPath,
    );
    final chooser = await LinkChooserDriver.show(
      tester,
      fixture.draft.toDocument(),
      source: source,
    );
    await chooser.open(tooltip: "Add link");
    await chooser.choose(fixture.source.resource);
    final saved = await chooser.save();
    expect(saved.links.single.first, fixture.source.resource);
    expect(saved.links.single.second, fixture.existingTarget);
    expect(fixture.backLinks(saved, fixture.existingTarget), [
      fixture.source.resource,
    ]);
  });

  testWidgets("normal link editing appends to an inverse in a selected form", (
    tester,
  ) async {
    final fixture = LinkChoicesFixture(
      abstractWrapper: true,
      nestedCollection: true,
    );
    final chooser = await LinkChooserDriver.show(
      tester,
      fixture.draft.toDocument(),
      source: fixture.source,
    );
    await chooser.open();
    await chooser.choose(fixture.existingTarget);
    final saved = await chooser.save();
    expect(saved.links.single.second, fixture.existingTarget);
    expect(fixture.backLinks(saved, fixture.existingTarget), [
      fixture.source.resource,
    ]);
  });

  test("opposite applied target rejects a forward compatible resource", () {
    final fixture = LinkChoicesFixture(incompatibleInverse: true);
    final result = fixture.draft.linkPlans(
      catalog: fixture.catalog,
      source: fixture.source,
    );
    final plans = (result as PortableLinkPlanReady).plans;
    expect(plans.single.targets, isNotEmpty);
    for (final target in plans.single.targets) {
      expect(target.automaticCounterpart, isFalse);
      expect(target.existing, isEmpty);
      expect(target.creatable, isEmpty);
      expect(target.disabledReason, "It takes no link from here");
    }
  });

  test("an unfinished direct inverse collection receives a reserved item", () {
    final fixture = LinkChoicesFixture(directCollection: true);
    fixture.draft.set(
      skir.ValueLocation(
        resource: fixture.existingTarget,
        path: editorRootPath.field("wrapper"),
      ),
      skir.DataValue.unfilled,
    );
    final plan = (fixture.draft.linkPlans(
      catalog: fixture.catalog,
      source: fixture.source,
    ) as PortableLinkPlanReady).plans.single;
    final target = plan.targets.singleWhere(
      (candidate) => candidate.resource == fixture.existingTarget,
    );
    final reference = fixture.draft.resolveReference(
      catalog: fixture.catalog,
      plan: plan,
      target: target,
    );
    fixture.draft.applyResolvedReference(reference);
    final items = fixture.draft
        .resource(fixture.existingTarget)!
        .authoredField("wrapper")!
        .authoredItems!;
    expect(items.map((item) => item.value.authoredLink?.target.resource), [
      fixture.source.resource,
    ]);
  });

  test("resolved collection inverse reserves one exact occurrence", () {
    final fixture = LinkChoicesFixture(directCollection: true);
    final plan = (fixture.draft.linkPlans(
      catalog: fixture.catalog,
      source: fixture.source,
    ) as PortableLinkPlanReady).plans.single;
    final target = plan.targets.singleWhere(
      (target) => target.resource == fixture.emptyTarget,
    );
    final reference = fixture.draft.resolveReference(
      catalog: fixture.catalog,
      plan: plan,
      target: target,
    );
    final insertion =
        (reference.materializations.single as ReferenceValueInsertion).intent;
    final opposite =
        (reference.connection.counterpart!
                as skir.CounterpartChoice_existingWrapper)
            .value;
    expect(
      opposite.id.location.path.segments.last,
      skir.PathSegment.createItem(id: insertion.item.id),
    );
    fixture.draft.applyResolvedReference(reference);
    final items = fixture.draft
        .resource(fixture.emptyTarget)!
        .authoredField("wrapper")!
        .authoredItems!
        .toList();
    expect(items.single.id, insertion.item.id);
    expect(
      items.single.value.authoredLink!.target.resource,
      fixture.source.resource,
    );
    final repeatedPlan = (fixture.draft.linkPlans(
      catalog: fixture.catalog,
      source: fixture.source,
    ) as PortableLinkPlanReady).plans.single;
    final repeatedTarget = repeatedPlan.targets.singleWhere(
      (choice) => choice.resource == fixture.emptyTarget,
    );
    final repeated = fixture.draft.resolveReference(
      catalog: fixture.catalog,
      plan: repeatedPlan,
      target: repeatedTarget,
    );
    expect(repeated.materializations, isEmpty);
    expect(
      (repeated.connection.counterpart!
              as skir.CounterpartChoice_existingWrapper)
          .value
          .id,
      opposite.id,
    );
  });

  test("automatic counterpart resolution leaves nested identity to explicit choice", () {
    final fixture = LinkChoicesFixture();
    final result = fixture.catalog.resolveScalarCounterpart(
      configuration: fixture.draft.resource(fixture.emptyTarget)!.configuration,
      resource: fixture.emptyTarget,
      endpoint: skir.EndpointId(value: "test.target"),
    );
    expect(result, isA<ResourceCounterpartChoiceRequired>());
    expect(fixture.draft.intents, isEmpty);
  });

  test("offers existing and new nested counterpart locations", () {
    final fixture = LinkChoicesFixture();

    final result = fixture.draft.linkPlans(
      catalog: fixture.catalog,
      source: fixture.source,
    );

    final plans = (result as PortableLinkPlanReady).plans;
    expect(plans, hasLength(1));
    final existing = plans.single.targets.singleWhere(
      (target) => target.resource == fixture.existingTarget,
    );
    expect(existing.automaticCounterpart, isFalse);
    expect(existing.existing, hasLength(1));
    expect(existing.existing.single.id.location.path, fixture.nestedLinkPath);
    expect(existing.creatable, isEmpty);

    final creatable = plans.single.targets.singleWhere(
      (target) => target.resource == fixture.emptyTarget,
    );
    expect(creatable.automaticCounterpart, isFalse);
    expect(creatable.existing, isEmpty);
    expect(creatable.creatable, hasLength(1));
    expect(
      creatable.creatable.single.containing.path,
      editorRootPath.field("wrapper"),
    );
    expect(creatable.creatable.single.selection, fixture.wrapperSelection);
  });

  test("stages a prepared nested counterpart and its reciprocal link", () {
    final fixture = LinkChoicesFixture();
    final plan = (fixture.draft.linkPlans(
      catalog: fixture.catalog,
      source: fixture.source,
    ) as PortableLinkPlanReady).plans.single;
    final target = plan.targets.singleWhere(
      (candidate) => candidate.resource == fixture.emptyTarget,
    );
    final slot = target.creatable.single;
    final prepared = skir.PreparedValue(
      content: skir.PreparedContent.wrapRecord(
        skir.AuthoringRecord(
          types: const [],
          configuration: fixture.wrapperSelection,
          fields: [
            skir.FieldValue(name: "back", value: skir.DataValue.unfilled),
            skir.FieldValue(
              name: "label",
              value: skir.DataValue.wrapStringValue("captured default"),
            ),
          ],
        ),
      ),
      findings: const [],
    );

    fixture.draft.connect(
      plan.source,
      target.resource,
      counterpart: skir.CounterpartChoice.createNew(
        containing: slot.containing,
        prepared: prepared,
      ),
    );

    final wrapper = switch (fixture.draft.read(
      skir.ValueLocation(
        resource: fixture.emptyTarget,
        path: editorRootPath.field("wrapper"),
      ),
    )) {
      PortablePathValue(value: final value) => value,
      _ => throw TestFailure("Expected a staged wrapper"),
    };
    expect(wrapper.authoredActualType, fixture.wrapperUse);
    expect(wrapper.authoredField("label")?.authoredString, "captured default");
    expect(
      wrapper.authoredField("back")?.authoredLink?.target.resource,
      fixture.source.resource,
    );
    expect(fixture.draft.links.single.secondLocation, fixture.nestedLinkPath);
  });

  testWidgets("the chooser lists what the Realm finds for the link, not every "
      "resource this panel holds", (tester) async {
    final fixture = LinkChoicesFixture();
    final chooser = await LinkChooserDriver.show(
      tester,
      fixture.draft.toDocument(),
      source: fixture.source,
    );
    chooser.realm.answerReadCollection = (_) async =>
        _targets([fixture.emptyTarget]);

    await chooser.open();

    expect(chooser.choice(fixture.emptyTarget), findsOneWidget);
    expect(chooser.choice(fixture.existingTarget), findsNothing);
    expect(
      chooser.realm.collectionReads.single.source,
      skir.CollectionReadSource.createLinkTargets(
        link: fixture.source,
        collection: null,
      ),
    );
  });

  testWidgets("a chooser the Realm does not answer says so and offers "
      "nothing", (tester) async {
    final fixture = LinkChoicesFixture();
    final chooser = await LinkChooserDriver.show(
      tester,
      fixture.draft.toDocument(),
      source: fixture.source,
    );
    chooser.realm.answerReadCollection = (_) async =>
        throw StateError("The link dropped");

    await chooser.open();

    expect(find.textContaining("The link dropped"), findsOneWidget);
    expect(chooser.choice(fixture.emptyTarget), findsNothing);
    expect(chooser.choice(fixture.existingTarget), findsNothing);
  });

  testWidgets("a target the Realm no longer allows stays unlinked, and the "
      "chooser stays open to pick another", (tester) async {
    final fixture = LinkChoicesFixture();
    final chooser = await LinkChooserDriver.show(
      tester,
      fixture.draft.toDocument(),
      source: fixture.source,
    );
    await chooser.open();
    final realm = chooser.realm
      ..answerReadCollection = (request) async =>
          request.among?.contains(fixture.existingTarget) ?? false
          ? _targets(const [])
          : chooser.realm.readCollection(request);

    await chooser.choose(fixture.existingTarget);

    // The list also builds a hidden copy of the message to measure it.
    expect(
      find.textContaining("can no longer be linked").hitTestable(),
      findsOneWidget,
    );
    expect(chooser.binding.dirty, isFalse);

    realm.answerReadCollection = null;
    await chooser.choose(fixture.existingTarget);
    final saved = await chooser.save();
    expect(saved.links.single.second, fixture.existingTarget);
  });

  testWidgets("a new order of the targets waits until the author asks for "
      "it", (tester) async {
    final fixture = LinkChoicesFixture();
    final chooser = await LinkChooserDriver.show(
      tester,
      fixture.draft.toDocument(),
      source: fixture.source,
    );
    final first = fixture.existingTarget;
    final second = fixture.emptyTarget;
    chooser.realm.answerReadCollection = (_) async => _targets([first, second]);
    await chooser.open();
    expect(chooser.isAbove(first, second), isTrue);

    chooser.realm
      ..answerReadCollection = ((_) async => _targets([second, first]))
      ..remoteChange((_) {});
    await tester.pumpAndSettle();
    expect(chooser.rangesRead, [0, 0]);
    expect(chooser.isAbove(first, second), isTrue);

    await chooser.showNewOrder();
    expect(chooser.isAbove(second, first), isTrue);
  });

  testWidgets("scrolling the chooser reads on, and a target far down can be "
      "linked", (tester) async {
    final fixture = LinkChoicesFixture();
    final crowd = _crowd(fixture, 250);
    final chooser = await LinkChooserDriver.show(
      tester,
      crowd.document,
      source: fixture.source,
    );
    await chooser.open();
    expect(chooser.rangesRead, [0]);

    await chooser.scrollTo(crowd.targets[160]);
    expect(chooser.rangesRead, [0, 100]);

    await chooser.choose(crowd.targets[160]);
    final saved = await chooser.save();
    expect(saved.links.single.second, crowd.targets[160]);
  });

  testWidgets("a selected target stays selected while the chooser scrolls far "
      "away and back", (tester) async {
    final fixture = LinkChoicesFixture();
    final crowd = _crowd(fixture, 500);
    final chooser = await LinkChooserDriver.show(
      tester,
      crowd.document,
      source: fixture.source,
    );
    await chooser.open();
    await chooser.scrollTo(crowd.targets[230]);
    await chooser.select(crowd.targets[230]);
    expect(chooser.isSelected(crowd.targets[230]), isTrue);

    await chooser.scrollTo(crowd.targets[450]);
    await chooser.scrollTo(crowd.targets[230], up: true);

    expect(chooser.isSelected(crowd.targets[230]), isTrue);
    expect(
      chooser.rangesRead.where((from) => from == 200),
      hasLength(1),
      reason: "the range of a selected row is never dropped",
    );
  });

  test(
    "a target that holds many links already has one way to take another",
    () {
      for (final direct in [true, false]) {
        final fixture = LinkChoicesFixture(
          directCollection: direct,
          nestedCollection: !direct,
        );
        for (var linked = 0; linked < 2; linked++) {
          fixture.linkToExistingTarget();
        }

        final (:plan, :target) = fixture.planned(fixture.existingTarget);
        expect(target.existing, hasLength(2));
        expect(plan.waysTo(target), hasLength(1));
        expect(
          plan.waysTo(target).single,
          isNot(isA<PortableExistingCounterpart>()),
        );
      }
    },
  );

  test("a target with room for another link can still give up one it has", () {
    final fixture = LinkChoicesFixture()..linkToExistingTarget();
    final (:plan, :target) = fixture.planned(fixture.existingTarget);
    final room = authoredFieldLocation(fixture.existingTarget, ["wrapper"]);

    expect(
      plan.waysTo(
        target.copyWith(
          creatable: [
            PortableNewCounterpartChoice(
              containing: room,
              selection: fixture.wrapperSelection,
            ),
          ],
        ),
      ),
      [
        isA<PortableCreatedCounterpart>(),
        PortableExistingCounterpart(target.existing.single),
      ],
    );
  });

  testWidgets("a target shows once, however many links its list holds", (
    tester,
  ) async {
    final fixture = LinkChoicesFixture(directCollection: true)
      ..linkToExistingTarget()
      ..linkToExistingTarget();
    final chooser = await LinkChooserDriver.show(
      tester,
      fixture.draft.toDocument(),
      source: fixture.source,
    );

    await chooser.open();

    expect(chooser.choice(fixture.existingTarget), findsOneWidget);
  });

  testWidgets("a link whose kind is not chosen says what to do first, and "
      "never asks the Realm", (tester) async {
    final fixture = LinkChoicesFixture(
      sourceTarget: skir.ResourceMatchTemplate.wrapType(
        skir.TypeTemplate.wrapParameter(
          skir.ParameterKey(owner: testTypeId("SourceLink"), index: 0),
        ),
      ),
    );
    final chooser = await LinkChooserDriver.show(
      tester,
      fixture.draft.toDocument(),
      source: fixture.source,
    );

    await chooser.open();

    expect(
      find.textContaining("Choose that kind first").hitTestable(),
      findsOneWidget,
    );
    expect(find.textContaining("failed"), findsNothing);
    expect(chooser.realm.collectionReads, isEmpty);
  });

  testWidgets("a target without room says whose link gives way", (
    tester,
  ) async {
    final fixture = LinkChoicesFixture()..linkToExistingTarget();
    final before = fixture.draft.links.single.first;
    final chooser = await LinkChooserDriver.show(
      tester,
      fixture.draft.toDocument(),
      source: fixture.source,
    );

    await chooser.open();
    expect(chooser.choice(fixture.existingTarget), findsOneWidget);
    await chooser.choose(
      fixture.existingTarget,
      "Replaces its link to ${before.value}",
    );

    final saved = await chooser.save();
    expect(
      saved
          .resource(fixture.existingTarget)!
          .authoredField("wrapper")!
          .authoredField("back")
          ?.authoredLink
          ?.target
          .resource,
      fixture.source.resource,
    );
  });

  testWidgets("link input hands its location to the link field builder", (
    tester,
  ) async {
    final fixture = LinkChoicesFixture();
    final wrapped = <skir.ValueLocation>[];
    await LinkChooserDriver.show(
      tester,
      fixture.draft.toDocument(),
      source: fixture.source,
      linkFieldBuilder: (context, location, control) {
        wrapped.add(location);
        return Semantics(
          label: "Wrapped link field",
          container: true,
          explicitChildNodes: true,
          child: control,
        );
      },
    );
    expect(wrapped, everyElement(fixture.source));
    expect(wrapped, isNotEmpty);
    expect(
      find.descendant(
        of: find.bySemanticsLabel("Wrapped link field"),
        matching: find.tooltip("Choose what to link"),
      ),
      findsOneWidget,
    );
  });

  testWidgets(
    "read only link input is never offered to the link field builder",
    (tester) async {
      final fixture = LinkChoicesFixture();
      final wrapped = <skir.ValueLocation>[];
      await LinkChooserDriver.show(
        tester,
        fixture.draft.toDocument(),
        source: fixture.source,
        readOnly: true,
        linkFieldBuilder: (context, location, control) {
          wrapped.add(location);
          return control;
        },
      );
      expect(wrapped, isEmpty);
      expect(find.tooltip("Choose what to link"), findsOneWidget);
    },
  );

  testWidgets(
    "link input preserves cancellation and chooses an exact location",
    (tester) async {
      final fixture = LinkChoicesFixture();
      final chooser = await LinkChooserDriver.show(
        tester,
        fixture.draft.toDocument(),
        source: fixture.source,
      );

      await chooser.open();
      await chooser.close();
      expect(chooser.binding.dirty, isFalse);

      await chooser.open();
      await chooser.choose(fixture.existingTarget);

      final saved = await chooser.save();
      expect(saved.links.single.second, fixture.existingTarget);
      expect(saved.links.single.secondLocation, fixture.nestedLinkPath);
      expect(
        saved
            .valueAt(
              authoredFieldLocation(fixture.existingTarget, [
                "wrapper",
                "back",
              ]),
            )
            ?.authoredLink
            ?.target
            .resource,
        fixture.source.resource,
      );
    },
  );

  testWidgets("link input prepares and chooses a new nested counterpart", (
    tester,
  ) async {
    final fixture = LinkChoicesFixture();
    final prepared = skir.PreparedValue(
      content: skir.PreparedContent.wrapRecord(
        skir.AuthoringRecord(
          types: const [],
          configuration: fixture.wrapperSelection,
          fields: [
            skir.FieldValue(name: "back", value: skir.DataValue.unfilled),
            skir.FieldValue(
              name: "label",
              value: skir.DataValue.wrapStringValue("prepared"),
            ),
          ],
        ),
      ),
      findings: const [],
    );
    skir.ValuePreparationRequest? request;
    final chooser = await LinkChooserDriver.show(
      tester,
      fixture.draft.toDocument(),
      source: fixture.source,
      prepareValue: (value) async {
        request = value;
        return prepared;
      },
    );

    await chooser.open();
    await chooser.choose(fixture.emptyTarget);

    expect(request?.recordSelection, fixture.wrapperSelection);
    final saved = await chooser.save();
    expect(saved.links.single.second, fixture.emptyTarget);
    expect(
      saved
          .valueAt(
            authoredFieldLocation(fixture.emptyTarget, ["wrapper", "back"]),
          )
          ?.authoredLink
          ?.target
          .resource,
      fixture.source.resource,
    );
    expect(
      saved
          .resource(fixture.emptyTarget)!
          .authoredField("wrapper")!
          .authoredField("label")!
          .authoredString,
      "prepared",
    );
    expect(saved.links.single.secondLocation, fixture.nestedLinkPath);
  });
}

/// The document of [fixture] with [count] more targets like its existing one,
/// which the Realm finds before the others.
({AuthoringDocument document, List<skir.ResourceId> targets}) _crowd(
  LinkChoicesFixture fixture,
  int count,
) {
  final document = fixture.draft.toDocument();
  final content = document.resource(fixture.existingTarget)!;
  final targets = [
    for (var index = 0; index < count; index++)
      skir.ResourceId(value: "resource:crowd-${1000 + index}"),
  ];
  return (
    document: document.copyWith(
      entries: {
        ...document.entries,
        for (final id in targets)
          id: skir.AuthoringResource(id: id, content: content),
      },
    ),
    targets: targets,
  );
}

skir.ReadCollectionResponse _targets(List<skir.ResourceId> found) =>
    skir.ReadCollectionResponse.createRows(
      rows: [
        for (final id in found)
          skir.CollectionReadRow(key: skir.resourceIdValue(id), resource: null),
      ],
      total: found.length,
    );

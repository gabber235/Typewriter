import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  test("the example realm holds content of the types it publishes", () {
    final document = ExampleRealm.document;

    expect(document.entries, isNotEmpty);
    for (final entry in document.entries.values) {
      expect(
        document.catalog.isFullyChosen(entry.content.configuration),
        isTrue,
        reason: "${entry.id.value} has a type the catalog knows",
      );
    }
  });

  test("everything the extensions say about their types can be used", () {
    final catalog = ExampleRealm.shipped.catalog;
    expect([
      for (final problem in catalog.snapshot.diagnostics)
        "${catalog.typeDefinitionName(problem.affected)}: ${problem.code}",
    ], isEmpty);
  });

  test("the large content has the sizes of a server built for years", () {
    final document = ExampleRealm.large.document;
    List<skir.ResourceId> ofType(String name) => [
      for (final entry in document.entries.values)
        if (document.catalog.typeDefinitionName(
              entry.content.configuration.definition,
            ) ==
            name)
          entry.id,
    ];
    int holds(skir.ResourceId id) => document.relations.ownedBy(id).length;

    final pages = ofType("Sequence");
    expect(ofType("Book").map(holds).max, greaterThan(200));
    expect(pages.map(holds), containsAll([5, 40, 300]));
    expect(
      [
        for (final page in pages)
          for (final field in document.resource(page)!.fields)
            if ((field.name, field.value) case (
              "chapter",
              skir.DataValue_namedWrapper(
                value: skir.NamedValue(
                  payload: skir.DataValue_stringValueWrapper(:final value),
                ),
              ),
            ))
              value.split(".").length,
      ].max,
      inInclusiveRange(8, 10),
    );
  });

  test("what the Realm finds wrong reaches the panel at its place", () async {
    final content = ExampleRealm.troubled;
    final double = testWorld([
      signedIn(ada, organization: acme),
      exampleRealm(content: content.document, review: content.review),
    ]).requireRealm;
    final observed =
        await double.publication.watch().first
            as AvailablePublicationObservation;
    final review =
        observed.view.status as skir.PublicationStatus_blockedWrapper;

    final issues = ResourceIssues.evaluate(
      document: double.document,
      publication: RealmPublicationView.blocked(review.value),
    );

    expect(
      {
        for (final issue in issues.findings)
          if (issue.blocksPublication && issue.current)
            "${content.nameOf(issue.primary!.resource)}: ${issue.diagnostic.message}",
      },
      containsAll([
        "Event: asks_the_way: Expected Boolean, found String",
        "Simple Action: pays_the_toll: `coins` is unknown",
        "Simple Message Action: reads_the_sign: `destination` is unknown",
      ]),
    );
  });

  for (final name in ["Book", "Variable"]) {
    test("a new $name starts as the Realm starts its type", () async {
      final double = testWorld([
        signedIn(ada, organization: acme),
        exampleRealm(),
      ]).requireRealm;
      final document = double.document;
      final type = document.entries.values
          .map((entry) => entry.content.configuration)
          .firstWhere(
            (it) => document.catalog.typeDefinitionName(it.definition) == name,
          );

      final answer = await double.commands.prepareValue(
        skir.ValuePreparationRequest(
          catalog: document.generation,
          target: skir.PreparationTarget.wrapRecord(type),
          suppliedValue: null,
        ),
      );

      final record = answer.content as skir.PreparedContent_recordWrapper;
      expect(
        {for (final field in record.value.fields) field.name: field.value},
        {
          for (final field in ExampleRealm.starts[type]!.fields)
            field.name: field.value,
        },
      );
    });
  }

  test("what a new resource decides itself is named after it", () async {
    final double = testWorld([
      signedIn(ada, organization: acme),
      exampleRealm(),
    ]).requireRealm;
    final catalog = double.document.catalog;
    final type = ExampleRealm.starts.keys.firstWhere(
      (it) => catalog.typeDefinitionName(it.definition) == "Deadline Event",
    );
    final id = skir.ResourceId(value: "rings_the_bell");

    final answer = await double.commands.prepareValue(
      skir.ValuePreparationRequest(
        catalog: double.document.generation,
        target: skir.PreparationTarget.createResource(
          id: id,
          configuration: type,
        ),
        suppliedValue: null,
      ),
    );

    final record = (answer.content as skir.PreparedContent_recordWrapper).value;
    final held = catalog.heldBy(id, record.configuration);
    final wrong = [
      for (final field in catalog.fields(held))
        if (record.fields.firstWhere((it) => it.name == field.template.key)
            case skir.FieldValue(:final name, :final value))
          if (value.authoredActualType case final actual?)
            if (!catalog.isReadableAs(
              skir.TypeUse.wrapNamed(actual),
              field.type!,
            ))
              name,
    ];
    expect(wrong, isEmpty);
  });

  test("resources can be dropped where the Realm lets them be dropped", () {
    final document = ExampleRealm.document;

    Map<String, Set<String>> named(
      Iterable<(skir.ResourceOperationId, Set<skir.ResourceId>)> drops,
    ) => {
      for (final (operation, destinations) in drops)
        if (destinations.isNotEmpty)
          operation.declaration: {for (final it in destinations) it.value},
    };

    for (final id in document.entries.keys) {
      expect(
        named([
          for (final operation in ExampleRealm.operations)
            if (operation.destinations case final destinations?)
              if (operation.availability!(document, [id]) ==
                  skir.OperationAvailability.enabled)
                (operation.definition.id, destinations(document, [id])),
        ]),
        named([
          for (final MapEntry(:key, :value)
              in ExampleRealm.answers.drops[id]!.entries)
            (key, value),
        ]),
        reason: ExampleRealm.content.nameOf(id),
      );
    }
  });

  test("an operation waits for the input the Realm asks for", () async {
    final double = testWorld([
      signedIn(ada, organization: acme),
      exampleRealm(),
    ]).requireRealm;
    final page = _resource("Static: Wallet");
    final move = _operation("MoveToOwner");

    final answer = await double.commands.prepareAuthoringAction(
      skir.PrepareAuthoringActionRequest(
        invocation: captureResourceOperationInvocation(
          document: double.document,
          targets: [page],
          invocationId: skir.InvocationId(value: "move"),
        ),
        action: skir.AuthoringAction.createOperation(
          capability: move.capability,
          input: null,
          choices: const [],
        ),
        context: skir.OperationWorkingContext.defaultInstance,
        inputRevision: 0,
      ),
    );

    final asked = answer as skir.AuthoringActionResult_needsInputWrapper;
    expect(
      [for (final problem in asked.value.problems) problem.path],
      [editorRootPath.field("destination")],
    );
  });

  test("a page moves to another book with what it holds", () {
    final page = _resource("Static: Wallet");
    final book = _resource("Book: Market days");

    final moved = _after((edit) => edit.moveTo([page], book));

    expect(moved.relations.ownerOf(page), book);
    expect(
      moved.relations.ownedBy(page),
      ExampleRealm.document.relations.ownedBy(page),
    );
  });

  test("a copied book holds copies that are linked with each other", () {
    final document = ExampleRealm.document;
    final book = _resource("Book: The drowned lighthouse");
    late List<skir.ResourceId> copies;

    final after = _after((edit) => copies = edit.duplicate([book]));

    Set<skir.ResourceId> held(
      AuthoringDocument document,
      skir.ResourceId owner,
    ) => {
      owner,
      for (final owned in document.relations.ownedBy(owner))
        ...held(document, owned),
    };
    final originals = held(document, book);
    final copied = held(after, copies.single);
    int within(AuthoringDocument document, Set<skir.ResourceId> members) =>
        document.links
            .where(
              (it) => members.contains(it.first) && members.contains(it.second),
            )
            .length;
    expect(copied, hasLength(originals.length));
    expect(copied.intersection(originals), isEmpty);
    expect(within(after, copied), within(document, originals));
    bool isOnlyFor(skir.ResourceId configuration, skir.ResourceId owner) =>
        document
            .resource(configuration)
            ?.authoredField("scope")
            ?.authoredField("target")
            ?.authoredLink
            ?.target
            .resource ==
        owner;
    expect(
      after.linkedWith([copies.single]),
      document.linkedWith([book])..removeWhere((it) => isOnlyFor(it, book)),
    );
    expect(held(after, book), originals);
  });

  test("a copied page stands in the book of the original", () {
    final page = _resource("Static: Wallet");
    late List<skir.ResourceId> copies;

    final after = _after((edit) => copies = edit.duplicate([page]));

    final book = ExampleRealm.document.relations.ownerOf(page);
    expect(book, isNotNull);
    expect(after.relations.ownerOf(copies.single), book);
    expect(after.relations.ownerOf(page), book);
  });

  test("a tag is linked with a book and unlinked again", () {
    final tag = _resource("Tag: Quest");
    final book = _resource("Book: Market days");

    final linked = _after((edit) => edit.linkWith([tag], book));
    expect(linked.linkedWith([book]), contains(tag));

    final edit = AuthoringEdit.fromDocument(linked)..unlinkFrom([tag], book);
    expect(edit.toDocument().linkedWith([book]), isNot(contains(tag)));
  });

  group("a formula is helped as the Realm helped", () {
    late FakeRealm double;
    late skir.ValueLocation message;

    setUp(() {
      double = testWorld([signedIn(ada, organization: acme), exampleRealm()])
          .requireRealm;
      message = _field("welcome", "message");
    });

    Future<List<String>> completed(
      String text, {
      skir.ValueLocation? at,
    }) async {
      final caret = text.indexOf("|");
      final source = text.replaceFirst("|", "");
      final answer = await double.commands.formulas.complete!(
        skir.CompleteFormulaRequest(
          generation: double.document.generation,
          context: skir.OperationWorkingContext.defaultInstance,
          at: at ?? message,
          source: source,
          caret: caret,
        ),
      );
      return [
        for (final item
            in (answer as skir.CompleteFormulaResponse_completionsWrapper)
                .value
                .items)
          source.replaceRange(
            item.replace.start,
            item.replace.end,
            item.insert,
          ),
      ];
    }

    test("by the names it can read", () async {
      expect(await completed("co|"), contains("coins"));
      expect(await completed("1 + kee|per"), contains("1 + keeper_reward"));
    });

    test("by what a value holds", () async {
      expect(
        await completed(
          "event.mes|",
          at: _field("says_the_light_burns", "condition"),
        ),
        contains("event.message"),
      );
    });

    test("inside a text only where it reads a value", () async {
      expect(await completed(r'"Your co|"'), isEmpty);
      expect(await completed(r'"Your ${co|}"'), contains(r'"Your ${coins}"'));
    });

    test("with what a saved text means", () async {
      final display = await double.commands.formulas.display!(
        skir.DisplayFormulaRequest(
          generation: double.document.generation,
          context: skir.OperationWorkingContext.defaultInstance,
          at: message,
        ),
      );
      final text =
          (display as skir.DisplayFormulaResponse_displayWrapper).value.text;
      final explained = await double.commands.formulas.explain!(
        skir.ExplainFormulaRequest(
          generation: double.document.generation,
          context: skir.OperationWorkingContext.defaultInstance,
          at: message,
          source: text,
        ),
      );
      final parts =
          (explained as skir.ExplainFormulaResponse_explanationWrapper)
              .value
              .parts;
      expect([
        for (final part in parts)
          text.substring(part.span.start, part.span.end),
      ], contains("coins"));
    });
  });

  testWidgets("the panel creates, deletes and undoes on the real definitions", (
    tester,
  ) async {
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      exampleRealm(),
    ]);
    final double = panel.world.requireRealm;
    final before = double.document.entries.keys.toSet();
    Set<skir.ResourceId> created() =>
        double.document.entries.keys.toSet().difference(before);

    await panel.tapOn(find.text("New book"));
    await panel.eventually(() => expect(created(), hasLength(1)));
    final book = created().single;

    // The keyboard is in the name of the new book, and leaves it with Escape.
    await panel.press(LogicalKeyboardKey.escape);
    await panel.resources.selectOnly([book]);
    await tester.holdKey(LogicalKeyboardKey.delete, weight: HoldWeight.light);
    await panel.eventually(() => expect(created(), isEmpty));

    await panel.tapOn(find.text("Undo"));
    await panel.eventually(() => expect(created(), {book}));
  });
}

skir.ResourceId _resource(String name) =>
    ExampleRealm.named.firstWhere((it) => it.$1 == name).$2;

RealmOperation _operation(String name) => ExampleRealm.operations.firstWhere(
  (it) => it.definition.id.declaration.endsWith(".$name"),
);

/// The formula in the variable [field] of the element named [element].
skir.ValueLocation _field(String element, String field) => skir.ValueLocation(
  resource: ExampleRealm.document.entries.values
      .firstWhere(
        (it) => ExampleRealm.content.nameOf(it.id).endsWith(": $element"),
      )
      .id,
  path: editorRootPath.field(field).field("formula"),
);

/// The example content once [change] is prepared and saved.
AuthoringDocument _after(void Function(AuthoringEdit edit) change) {
  final edit = AuthoringEdit.fromDocument(ExampleRealm.document);
  change(edit);
  return (AuthoringEdit.fromDocument(
    ExampleRealm.document,
  )..applyPrepared(edit.prepare())).toDocument();
}

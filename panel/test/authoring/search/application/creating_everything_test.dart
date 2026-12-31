import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  testWidgets("everything the search offers to create in a place is created "
      "there without a question, and every type has a place", (tester) async {
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      exampleRealm(),
    ]);
    final document = panel.workingDocument;
    final catalog = document.catalog;
    final search = await panel.creationSearch();
    // One place of each kind, and the Realm itself.
    final places = {
      null: null,
      for (final entry in document.entries.values)
        if (document.ownerFilter(entry.id) case final filter?)
          entry.content.configuration: (id: entry.id, filter: filter),
    };
    final everything = [
      for (final type in catalog.creatableTypes)
        for (final choice in catalog.creationChoices(type))
          if (catalog.isFullyChosen(choice.configuration)) choice.configuration,
    ];
    // Every offer is checked, and a short run makes some of them, once each.
    final making = Cases.now.of(everything, short: 12).toSet();
    final offered = <skir.TypeSelection>{};
    final created = <skir.TypeSelection>{};
    final problems = <String>[];

    for (final place in places.values) {
      search.updateQuery(
        [?place?.filter.text, createAction.filter.text].join(" "),
      );
      await panel.settle();
      for (final option in search.creationOptions) {
        // Without a place in the query, only what needs none is made.
        final scopes = catalog.scopeSelectors(option.configuration);
        if (place == null && scopes.isNotEmpty) continue;
        final where =
            "${option.label} (${catalog.typeDefinitionName(option.type)}) in "
            "${place?.filter.value.text ?? "the Realm"}";
        final outcome = panel.workingDocument.creationContext(
          option.configuration,
          option.query.selectorValues,
        );
        if (outcome is! CreationScoped) {
          problems.add("$where: $outcome");
          continue;
        }
        // A page is asked for where only the Book around it is named.
        if (place != null &&
            !panel.workingDocument
                .resolveScopes(
                  option.configuration,
                  option.query.selectorValues,
                )
                .any((scope) => scope.selector.route.endpoints.length == 1)) {
          continue;
        }
        offered.add(option.configuration);
        if (!making.contains(option.configuration) ||
            Cases.now == Cases.short &&
                created.contains(option.configuration)) {
          continue;
        }

        final run = await panel.create(
          ResourceCreationRequest(
            type: option.type,
            configuration: option.configuration,
          ),
          context: outcome.context,
        );

        if (!run.done) {
          problems.add("$where: asks a question");
          for (var step = 0; step < 4 && !run.done; step++) {
            await panel.press(LogicalKeyboardKey.escape);
          }
          continue;
        }
        if (run.error case final error?) {
          problems.add(
            "$where: $error ${error is CreationFailure ? error.details : ""}",
          );
          continue;
        }
        created.add(option.configuration);
        final owners = panel.workingDocument.relations.ownerPath(
          run.created!.resourceId,
        );
        if (place != null && !owners.owners.contains(place.id)) {
          problems.add("$where: landed elsewhere");
        }
      }
    }

    expect(problems, isEmpty);
    expect(offered, everything.toSet());
    expect(created, making);
  });

  testWidgets("a page offers only what its own fields can hold, also as a "
      "value of the filters", (tester) async {
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      exampleRealm(),
    ]);
    final search = await panel.creationSearch();
    Future<Set<String>> offered(String query) async {
      search.updateQuery("$query action:Create");
      await panel.settle();
      return {
        for (final option in search.creationOptions)
          panel.workingDocument.catalog.typeDefinitionName(option.type),
      };
    }

    final people = await offered('page:"People of the harbour"');
    final sequence = await offered('page:"Arrival at the quay"');

    expect(people, isNotEmpty);
    expect(sequence, isNotEmpty);
    expect(people.intersection(sequence), {
      "Area",
      "Note",
      "Use Book",
    }, reason: "both hold what is there for who writes, and a use of a book");

    Future<Iterable<String>> pages(String others) async {
      search.updateQuery("$others action:Create");
      await panel.settle();
      final scope = search.queryContext.selectorExpression;
      return (await search.completeSelector(
        SearchSelectorCompletionRequest(
          selectorId: "page",
          partial: "",
          scope: scope,
        ),
      )).values.map((value) => value.text);
    }

    final forPeople = await pages(
      'type:"${people.difference(sequence).first}"',
    );
    expect(forPeople, contains("People of the harbour"));
    expect(forPeople, isNot(contains("Arrival at the quay")));
  });
}

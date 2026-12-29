import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  final chain = ChainFixture(
    {
      "Smith": const [
        ChainLink("Pay", values: {"amount": "100"}),
      ],
      "Pay": const [],
    },
    inputs: {
      "Pay": {
        "amount": rewardAmountType,
        "note": skir.TypeUse.createNullable(value: rewardAmountType),
      },
    },
  );
  const link = "Link from Smith to Pay";
  List<LinkInput> stored(PanelDriver panel) =>
      panel.working.linkInputsAt(chain.recordOf("Smith", 0));

  testWidgets("a selected link shows what it fills in, and fills in an input "
      "that is still open", (tester) async {
    final panel = await tester.pumpPanel(adaServing(chain.document));
    await panel.openSurface(chain.page);

    await panel.item(link).select();
    expect(panel.field("amount").value, "100");
    await panel.tapOn(find.byTooltip("Fill in note"));

    await panel.eventually(
      () => expect(
        [for (final row in stored(panel)) row.item],
        [chain.inputId("amount"), chain.inputId("note")],
      ),
    );
    expect(find.byTooltip("Fill in note"), findsNothing);
  });

  testWidgets("what a link fills in can be cleared, which leaves the input "
      "open again", (tester) async {
    final panel = await tester.pumpPanel(adaServing(chain.document));
    await panel.openSurface(chain.page);

    await panel.item(link).select();
    await panel.tapOn(find.byTooltip("Clear amount"));

    expect([for (final row in stored(panel)) row.item], [null, null]);
    expect(find.byTooltip("Fill in amount"), findsOneWidget);
  });

  testWidgets("an input an entry has because of what runs it is filled in like "
      "one its creator added", (tester) async {
    final greeting = ChainFixture(
      {
        "Smith": const [ChainLink("Greet")],
        "Greet": const [],
      },
      needs: {"protagonist": rewardAmountType},
    );
    final panel = await tester.pumpPanel(adaServing(greeting.document));
    await panel.openSurface(greeting.page);

    await panel.item("Link from Smith to Greet").select();
    await panel.tapOn(find.byTooltip("Fill in protagonist"));

    await panel.eventually(
      () => expect(find.byTooltip("Clear protagonist"), findsOneWidget),
    );
    expect(
      [
        for (final row in panel.working.linkInputsAt(
          greeting.recordOf("Smith", 0),
        ))
          (row.input?.name, row.item),
      ],
      [("protagonist", greeting.inputId("protagonist"))],
    );
  });

  testWidgets("a creator chooses the type of an input from all types", (
    tester,
  ) async {
    final panel = await tester.pumpPanel(adaServing(chain.document));
    await panel.openSurface(chain.page);

    await panel.item("Pay").select();
    await panel.tapOn(find.text("amount").first);
    await panel.tapOn(find.widgetWithText(ChoiceWell, "Number"));
    await TypeChooserDriver(tester).choose("Text");

    expect(
      panel.working.inputsOf(chain.entry("Pay")).first.type,
      skir.TypeUse.wrapScalar(skir.ScalarKind.text),
    );
  });

  group("a type that a variable holds", () {
    final parties = ChainFixture(
      {"Pay": const [], "Party": const []},
      inputs: {
        "Pay": {"amount": rewardAmountType},
      },
    );
    final party = skir.TypeUse.createNamed(
      definition: thingDefinition,
      arguments: [
        skir.TypeUse.createNamed(
          definition: contentTypeDefinition(
            parties.entry("Party").value,
            "keys",
          ),
          arguments: const [],
        ),
      ],
    );
    skir.TypeUse? chosen(PanelDriver panel) =>
        panel.working.inputsOf(parties.entry("Pay")).single.type;
    Finder type(String name) => find.widgetWithText(ChoiceWell, name);

    /// The open choice of the type of the input of Pay, where the Realm offers
    /// types as [answer] does.
    Future<(PanelDriver, TypeChooserDriver)> choosing(
      WidgetTester tester,
      Future<skir.OfferTypesResponse> Function(skir.OfferTypesRequest) answer,
    ) async {
      final panel = await tester.pumpPanel(adaServing(parties.document));
      panel.world.requireRealm.answerOfferTypes = answer;
      await panel.openSurface(parties.page);
      await panel.item("Pay").select();
      await panel.tapOn(find.text("amount").first);
      await panel.tapOn(type("Number"));
      return (panel, TypeChooserDriver(tester));
    }

    testWidgets("is chosen by the name of that variable, and follows it", (
      tester,
    ) async {
      final asked = <skir.ResourceId>[];
      final (panel, chooser) = await choosing(tester, (request) async {
        asked.add(request.at.resource);
        return skir.OfferTypesResponse.createOffered(types: [party]);
      });
      await chooser.choose("Party");

      expect(asked, [parties.entry("Pay")]);
      expect(chosen(panel), party);
      expect(type("Party"), findsOneWidget);

      panel.world.requireRealm.remoteChange(
        (edit) => edit.set(
          authoredFieldLocation(parties.entry("Party"), ["name"]),
          textValue("Squad"),
        ),
      );
      await panel.settle();
      expect(type("Squad"), findsOneWidget);
      expect(chosen(panel), party);
    });

    testWidgets("can be what a list is of", (tester) async {
      final (panel, chooser) = await choosing(
        tester,
        (_) async => skir.OfferTypesResponse.createOffered(types: [party]),
      );
      await chooser.choose("List<not chosen>");
      await panel.tapOn(find.textContaining(": Choose"));
      await chooser.choose("Party");
      await panel.tapOn(find.widgetWithText(Button, "Choose"));

      expect(
        chosen(panel),
        skir.TypeUse.createNamed(
          definition: testTypeId("List"),
          arguments: [party],
        ),
      );
      expect(type("List<Party>"), findsOneWidget);
    });

    for (final (how, answer) in [
      (
        "fails",
        () => Future<skir.OfferTypesResponse>.error(
          StateError("The Realm is away"),
        ),
      ),
      ("never answers", () => Completer<skir.OfferTypesResponse>().future),
    ]) {
      testWidgets("is missing when the Realm $how, and every other type can "
          "still be chosen", (tester) async {
        final (panel, chooser) = await choosing(tester, (_) => answer());
        await chooser.choose("Text");

        expect(chosen(panel), skir.TypeUse.wrapScalar(skir.ScalarKind.text));
      });
    }
  });
}

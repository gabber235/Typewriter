import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  final gate = ReusedBookFixture({"south": null, "north": "9"});

  List<String> looks(
    ReusedBookFixture gate,
    void Function(AuthoringEdit edit) change,
  ) {
    final edit = AuthoringEdit.fromDocument(gate.document);
    change(edit);
    return gate.document.usesToLookAt(edit.toDocument());
  }

  test("a book knows its uses by name and what each fills in", () {
    final document = gate.document;

    expect(document.usesOf(gate.book), [gate.use("north"), gate.use("south")]);
    expect(document.filledPerUse(gate.book), [gate.width]);
    expect(
      document.filledBy(gate.use("north"), gate.width)?.authoredString,
      "9",
    );
    expect(document.filledBy(gate.use("south"), gate.width), isNull);
    expect(document.inletsOf(gate.use("north"), document.catalog), [
      gate.inlet,
    ]);
  });

  test("a field that goes is named for the uses that filled it in", () {
    expect(looks(gate, (edit) => edit.remove(gate.filled, gate.fill)), [
      "North loses what it has for Width",
    ]);
  });

  test("a book that stops being reusable is told for every use, also when "
      "none of them filled anything in", () {
    final once = namedRecordOf(typeUse("Once"), const {});
    expect(
      looks(gate, (edit) => edit.set(valueAt(gate.book, ["reuse"]), once)),
      [
        "North stops working, because Gate runs once",
        "South stops working, because Gate runs once",
      ],
    );

    final empty = ReusedBookFixture({"north_gate": null});
    expect(
      looks(empty, (edit) {
        edit
          ..remove(empty.filled, empty.fill)
          ..set(valueAt(empty.book, ["reuse"]), once);
      }),
      ["North gate stops working, because Gate runs once"],
    );
  });

  test("a book that already ran once says nothing about it again", () {
    final edit = AuthoringEdit.fromDocument(gate.document)
      ..set(
        valueAt(gate.book, ["reuse"]),
        namedRecordOf(typeUse("Once"), const {}),
      );
    final once = edit.toDocument();
    edit.set(valueAt(gate.book, ["title"]), textValue("Old gate"));

    expect(once.usesToLookAt(edit.toDocument()), isEmpty);
  });

  test("a title is told the way its author wrote it", () {
    final edit = AuthoringEdit.fromDocument(gate.document)
      ..set(valueAt(gate.book, ["title"]), textValue("TollGate"));
    final named = edit.toDocument();
    edit.set(
      valueAt(gate.book, ["reuse"]),
      namedRecordOf(typeUse("Once"), const {}),
    );

    expect(
      named.usesToLookAt(edit.toDocument()).first,
      "North stops working, because TollGate runs once",
    );
  });

  test("a field that must be filled in is named for the uses without it", () {
    expect(
      looks(
        gate,
        (edit) => edit.set(gate.requiredAt, skir.DataValue.wrapBoolean(true)),
      ),
      ["South has to fill in Width"],
    );
  });

  test("an inlet that goes is named for what has a link to it", () {
    expect(looks(gate, (edit) => edit.delete(gate.inlet)), [
      "Bell has a link to open it",
    ]);
  });

  test("a change that breaks no use names none", () {
    expect(looks(gate, (edit) => edit.delete(gate.use("north"))), isEmpty);
    expect(
      looks(
        gate,
        (edit) => edit.set(valueAt(gate.width, ["name"]), textValue("wide")),
      ),
      isEmpty,
    );
  });

  test("a book viewed as a use shows what that use fills in, and its own value "
      "for what it leaves open", () {
    String? seen(Map<skir.ResourceId, skir.ResourceId> viewed) => gate.document
        .fieldsViewedAs(gate.width, gate.document.resource(gate.width)!, viewed)
        .firstWhere((field) => field.name == "value")
        .value
        .authoredString;

    expect(seen(const {}), "3");
    expect(seen({gate.book: gate.use("north")}), "9");
    expect(seen({gate.book: gate.use("south")}), "3");
  });

  Set<skir.ResourceId> offeredTo(skir.ResourceId resource, String field) => {
    for (final plan in (AuthoringEdit.fromDocument(gate.document).linkPlans(
      catalog: gate.catalog,
      source: valueAt(resource, [field]),
    ) as PortableLinkPlanReady).plans)
      for (final target in plan.targets)
        if (target.disabledReason == null) target.resource,
  };

  test("an outlet is offered to what leads to entries in its own book", () {
    expect(offeredTo(gate.chime, "to"), contains(gate.outlet));
    expect(offeredTo(gate.bell, "to"), isNot(contains(gate.outlet)));
    expect(offeredTo(gate.use("north"), "book"), {gate.book, gate.town});
  });

  test("a use of a book holds no entries, so none can move onto it", () {
    expect(offeredTo(gate.bell, "page"), {
      gate.page,
      gate.townPage,
      gate.square,
    });
  });

  test("a link offers a use through an inlet that leads to what it takes, and "
      "says which inlet it went through", () {
    final edit = AuthoringEdit.fromDocument(gate.document);
    final source = valueAt(gate.chime, ["to"]);
    final plan = (edit.linkPlans(
      catalog: gate.catalog,
      source: source,
    ) as PortableLinkPlanReady).plans.single;
    final through = [
      for (final target in plan.targets)
        if (target.inlet != null) (target.resource, target.inlet),
    ];
    expect(
      through,
      unorderedEquals([
        (gate.use("north"), gate.inlet),
        (gate.use("south"), gate.inlet),
      ]),
    );

    edit.applyResolvedReference(
      edit.resolveReference(
        catalog: gate.catalog,
        plan: plan,
        target: plan.targets.singleWhere(
          (target) => target.resource == gate.use("south"),
        ),
      ),
    );

    final document = edit.toDocument();
    final stored = document.valueAt(source)?.authoredLink?.target;
    expect((stored?.resource, stored?.inlet), (gate.use("south"), gate.inlet));
    expect(
      document.links
          .where((link) => link.first == gate.chime)
          .map((link) => (link.second, link.inlet)),
      contains((gate.use("south"), gate.inlet)),
    );
  });
}

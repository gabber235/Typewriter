import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

/// Fields whose type follows from another choice, on what the engine publishes
/// and the Realm answered.
void main() {
  final event = _named("Variable Event: visits_changed");
  final condition = _at(event, ["condition"]);
  final variable = _at(event, ["variable"]);
  final north = _named("Use Book: north_gate");
  final south = _named("Use Book: south_gate");
  final gate = _named("Book: Toll gate");
  final price = _named("Definition: gate_price");

  testWidgets("a condition on a number variable can compare it", (
    tester,
  ) async {
    final panel = await _inspect(tester, event);

    expect(find.textContaining(_dead), findsNothing);
    await panel.tapOn(_choices);
    await panel.tapOn(find.text("Only when"));
    await panel.field("Runs formula").submit("value >= 10");

    await panel.eventually(
      () => expect(
        panel.document.valueAt(condition)?.describe(panel.document),
        "value >= 10",
      ),
    );
    final stored = panel.document.valueAt(condition)!.authoredActualType!;
    expect(
      stored.namesContent,
      isTrue,
      reason: "it reads the value as whatever the variable holds",
    );
  });

  testWidgets("a use that fills in nothing gets an empty field, and one that "
      "does shows its value", (tester) async {
    final panel = await _inspect(tester, gate);
    await panel.tapOn(find.text("Reuse"));

    expect(find.text("Uses (2)"), findsOneWidget);
    expect(find.textContaining(_dead), findsNothing);
    expect(panel.field("Gate price of North gate").value, "5");

    await panel.field("Gate price of North gate").enter("7");
    await panel.eventually(
      () => expect(
        panel.document.filledBy(north, price)?.describe(panel.document),
        "7",
      ),
    );
    expect(panel.document.filledBy(south, price), isNull);
    expect(
      find.text("The book's own value counts here"),
      findsOneWidget,
      reason: "only the south gate leaves the price to the book",
    );
    expect(
      panel.realm.contentTypeAsks.first.resources,
      unorderedEquals([north, south]),
      reason: "one ask for everything shown",
    );
  });

  testWidgets("a use that holds nothing yet can be filled in", (tester) async {
    final panel = await _inspect(tester, south);
    panel.editing
        .edit(
          label: "Empty",
          apply: (edit) =>
              edit.set(_at(south, ["values"]), skir.DataValue.unfilled),
        )
        .requireAccepted();
    await panel.settle();

    await panel.tapOn(find.byType(Switch));
    await panel.field("Value").enter("4");
    await panel.eventually(
      () => expect(
        panel.document.filledBy(south, price)?.describe(panel.document),
        "4",
      ),
    );
  });

  testWidgets("before a variable is chosen the condition says so and stays "
      "locked", (tester) async {
    await _inspect(
      tester,
      event,
      answer: (request) => {
        _type(event, "T"): skir.ContentTypeMeaning.wrapWaitsFor(variable),
        _type(event, "C"): skir.ContentTypeMeaning.wrapWaitsFor(variable),
      },
    );

    expect(find.text("Choose a Variable first."), findsWidgets);
    expect(find.text("Runs"), findsOneWidget);
    expect(find.text("Yes"), findsOneWidget, reason: "what is saved shows");
    expect(
      find.textContaining("Inputs"),
      findsNothing,
      reason: "changes that change nothing have nothing to say",
    );
    expect(find.textContaining(_dead), findsNothing);
    expect(_choices, findsNothing);
  });

  testWidgets("a type that cannot be worked out says the Realm's reason", (
    tester,
  ) async {
    await _inspect(
      tester,
      event,
      answer: (request) => {
        _type(event, "T"): skir.ContentTypeMeaning.createUnavailable(
          code: "gone",
          message: "This follows from visits, which has a problem.",
          at: event,
        ),
      },
    );

    expect(
      find.text("This follows from visits, which has a problem."),
      findsWidgets,
    );
  });

  testWidgets("a value of another type stays until someone replaces it", (
    tester,
  ) async {
    var type = _number;
    final panel = await _inspect(
      tester,
      gate,
      answer: (request) => ExampleRealm.answers.contentTypesWith(
        request.resources,
        _number,
        type,
      ),
    );
    await panel.tapOn(find.text("Reuse"));
    final filled = _at(north, ["values", price.value]);
    final saved = panel.document.valueAt(filled);
    expect(panel.field("Gate price of North gate").value, "5");

    type = _text;
    _touch(panel, price);
    await panel.eventually(() => expect(find.text("Replace"), findsOneWidget));
    expect(find.text("5"), findsOneWidget);
    expect(
      find.text("This is saved here, but the field now takes Text."),
      findsOneWidget,
    );
    expect(panel.document.valueAt(filled), saved);

    await tester.ensureVisible(find.text("Replace"));
    await panel.tapOn(find.text("Replace"));
    expect(find.text("Replace"), findsNothing);
    expect(panel.document.valueAt(filled), isNot(saved));

    await panel.pressPrimary(LogicalKeyboardKey.keyZ);
    await panel.eventually(() => expect(panel.document.valueAt(filled), saved));
  });

  testWidgets("the last known type counts until the next answer, and a late "
      "one never replaces a newer one", (tester) async {
    final waiting = <Completer<skir.ResolveContentTypesResponse>>[];
    final panel = await _inspect(tester, event);
    panel.realm.answerContentTypes = (_) {
      waiting.add(Completer());
      return waiting.last.future;
    };
    expect(_choices, findsOneWidget);

    Future<void> ask() async {
      final before = waiting.length;
      _touch(panel, event);
      await panel.eventually(() => expect(waiting, hasLength(before + 1)));
    }

    await ask();
    await ask();
    expect(_choices, findsOneWidget);
    expect(find.textContaining(_dead), findsNothing);

    waiting.last.complete(
      contentTypesAre({
        _type(event, "T"): skir.ContentTypeMeaning.wrapWaitsFor(variable),
      }),
    );
    await panel.eventually(() => expect(_choices, findsNothing));
    waiting.first.complete(
      contentTypesAre({
        _type(event, "T"): skir.ContentTypeMeaning.wrapSameAs(_number),
      }),
    );
    await panel.settle();
    expect(_choices, findsNothing);
  });

  testWidgets("typing asks once it rests, and what is not applied counts", (
    tester,
  ) async {
    final panel = await _inspect(tester, event);
    final before = panel.realm.contentTypeAsks.length;

    for (final typed in ["v", "vi", "vis", "visi"]) {
      _rename(panel, event, typed);
      await tester.pump(const Duration(milliseconds: 50));
    }
    await panel.eventually(
      () => expect(panel.realm.contentTypeAsks, hasLength(before + 1)),
    );
    final sent = panel.realm.contentTypeAsks.last.context.overlay.upserts;
    expect(
      sent.map((it) => it.content.authoredField("name")?.authoredString),
      contains("visi"),
    );
  });

  testWidgets("a type that is on its way shows no error, and says so when it "
      "takes long", (tester) async {
    final waiting = Completer<skir.ResolveContentTypesResponse>();
    final panel = await _inspect(tester, gate, held: (_) => waiting.future);
    await panel.eventually(() => expect(find.text("Reuse"), findsOneWidget));
    await tester.tap(find.text("Reuse"));
    await panel.eventually(() => expect(find.text("Uses (2)"), findsOneWidget));
    expect(find.textContaining(_dead), findsNothing);
    expect(find.text("Replace"), findsNothing);
    await panel.eventually(
      () => expect(find.text("Looking up what fits here"), findsWidgets),
    );
    expect(find.textContaining(_dead), findsNothing);

    waiting.complete(
      contentTypesAre(ExampleRealm.answers.contentTypes([north, south])),
    );
    await panel.eventually(
      () => expect(panel.field("Gate price of North gate").value, "5"),
    );
    expect(find.text("Looking up what fits here"), findsNothing);
  });
}

/// What the renderer says of a field it has no way to edit.
final _dead = RegExp("cannot be shown|cannot be changed");

/// The choices of when an event runs, which stand there once it can be chosen.
final _choices = find.text("Always");

/// What the price of the toll gate takes.
final _number = ExampleRealm.document
    .resource(_named("Definition: gate_price"))!
    .configuration
    .arguments
    .single
    .type;

final _text = skir.TypeUse.wrapScalar(skir.ScalarKind.text);

skir.TypeDefinitionId _type(skir.ResourceId resource, String name) =>
    (derivedType(resource, name) as skir.TypeUse_namedWrapper).value.definition;

skir.ValueLocation _at(skir.ResourceId resource, List<String> fields) =>
    authoredFieldLocation(resource, fields);

skir.ResourceId _named(String named) =>
    ExampleRealm.named.firstWhere((it) => it.$1 == named).$2;

var _renames = 0;

/// Changes something in [resource] that no type depends on.
void _touch(PanelDriver panel, skir.ResourceId resource) =>
    _rename(panel, resource, "renamed_${_renames++}");

void _rename(PanelDriver panel, skir.ResourceId resource, String name) => panel
    .editing
    .edit(
      label: "Rename",
      apply: (edit) => edit.set(
        _at(resource, ["name"]),
        skir.DataValue.wrapStringValue(name),
      ),
    )
    .requireAccepted();

extension on PanelDriver {
  FakeRealm get realm => world.requireRealm;
  RealmEditing get editing => container.read(realmEditingProvider(_scope));
  AuthoringDocument get document => editing.document;
}

final _scope = AuthoringScope(
  organizationId: acme.organizationId,
  realmId: skir.recordId("realm_instance:main"),
);

Future<PanelDriver> _inspect(
  WidgetTester tester,
  skir.ResourceId resource, {
  Map<skir.TypeDefinitionId, skir.ContentTypeMeaning> Function(
    skir.ResolveContentTypesRequest request,
  )?
  answer,
  Future<skir.ResolveContentTypesResponse> Function(
    skir.ResolveContentTypesRequest request,
  )?
  held,
}) {
  final document = ExampleRealm.document;
  return tester.pumpPanel(
    [
      signedIn(ada, organization: acme),
      exampleRealm(content: document),
      if (held ??
              (answer == null
                  ? null
                  : (request) async => contentTypesAre(answer(request)))
          case final respond?)
        contentTypes(respond),
      selected([AuthoringResourceIdentifier.inScope(_scope, resource)]),
    ],
    at: PanelLocation.route(
      const RealmRouteTree().surface(_scope, document.open(resource)),
    ),
    // The shapes of what loads keep moving, so they never settle.
    settle: held == null,
  );
}

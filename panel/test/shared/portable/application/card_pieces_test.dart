import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

final _element = typeDefinition("Element", namespace: "pieces_test");
final _shop = typeDefinition("Shop", namespace: "pieces_test");
final _guide = typeDefinition("Guide", namespace: "pieces_test");
final _bakery = typeDefinition("Bakery", namespace: "pieces_test");
final _kiosk = typeDefinition("Kiosk", namespace: "pieces_test");

final _shape = skir.PresentationPartId(owner: _element, name: "card.shape");
final _besideIt = skir.PresentationPartId(owner: _element, name: "card.sign");
const _role = skir.PresentationRole.item;

skir.PresentationShape _bitten(double radius) => skir.PresentationShape(
  top: skir.PresentationEdge(
    steps: [skir.PresentationEdgeStep.createBite(radius: radius)],
  ),
  bottom: null,
);

final _plain = _bitten(1);
final _ticket = _bitten(7);
final _sign = _bitten(3);

/// What [type] says about the card, as a layout of its own or only as pieces.
(skir.PresentationDescriptor, skir.PresentationMaterial) _says(
  String name,
  skir.TypeDefinitionId type, {
  required bool pieces,
  skir.PresentationShape? shape,
  List<skir.PresentationNode> nodes = const [],
}) {
  final descriptor =
      (inspectorDescriptor(name, type, namespace: "pieces_test").toMutable()
            ..roles = [_role]
            ..pieces = pieces)
          .toFrozen();
  final material = (inspectorMaterial(descriptor, [
    ...nodes,
    if (shape != null)
      presentationNode(
        "$name.shape",
        skir.PresentationElement.createPartValue(
          key: _shape,
          value: skir.PresentationPartValue.wrapShape(shape),
        ),
      ),
  ]).toMutable()..role = _role).toFrozen();
  return (descriptor, material);
}

CheckedEditorCatalog _catalog(
  List<(skir.PresentationDescriptor, skir.PresentationMaterial)> said,
) => testCheckedCatalog(
  types: [
    for (final (type, ancestors) in [
      (_element, <skir.TypeDefinitionId>[]),
      (_shop, [_element]),
      (_guide, [_element]),
      (_bakery, [_shop, _element]),
      (_kiosk, [_shop, _guide, _element]),
    ])
      declaredRecord(type, fields: const {}, parents: ancestors),
  ],
  presentations: [for (final (descriptor, _) in said) descriptor],
  presentationMaterials: [for (final (_, material) in said) material],
);

void main() {
  final card = _says("card", _element, pieces: false);
  final plain = _says("plain", _element, pieces: true, shape: _plain);
  final tickets = _says("tickets", _shop, pieces: true, shape: _ticket);
  final signs = _says("signs", _guide, pieces: true, shape: _sign);

  ({skir.PresentationShape? shape, String? problem}) shapeOf(
    CheckedEditorCatalog catalog,
    skir.TypeDefinitionId type,
  ) {
    final given = catalog.partValue(completeSelection(type), _shape, _role);
    return (
      shape: switch (given.value) {
        skir.PresentationPartValue_shapeWrapper(:final value) => value,
        _ => null,
      },
      problem: given.problem,
    );
  }

  test("a type gets the shape of the nearest type that has one", () {
    final catalog = _catalog([
      card,
      plain,
      tickets,
      _says("bakery", _bakery, pieces: true),
    ]);

    expect(shapeOf(catalog, _element).shape, _plain);
    expect(shapeOf(catalog, _guide).shape, _plain);
    expect(shapeOf(catalog, _shop).shape, _ticket);
    expect(shapeOf(catalog, _bakery).shape, _ticket);
  });

  test("two unrelated types that both give a shape are named", () {
    final both = _catalog([card, plain, tickets, signs]);

    expect(shapeOf(both, _kiosk).shape, isNull);
    expect(
      shapeOf(both, _kiosk).problem,
      allOf(contains("pieces_test:tickets"), contains("pieces_test:signs")),
    );
    final settled = _catalog([
      card,
      plain,
      tickets,
      signs,
      _says("kiosk", _kiosk, pieces: true, shape: _sign),
    ]);
    expect(shapeOf(settled, _kiosk).shape, _sign);
  });

  test("a value none of the types above says is no problem", () {
    final catalog = _catalog([card, tickets]);

    expect(shapeOf(catalog, _guide), (shape: null, problem: null));
  });

  test("a type that only says a piece keeps the card of the wider type", () {
    final catalog = _catalog([card, plain, tickets]);

    EditorPresentationSelection cardOf(skir.TypeDefinitionId type) =>
        catalog.selectPresentation(completeSelection(type), _role);
    final bakery = cardOf(_bakery) as SelectedEditorPresentation;
    expect(bakery.descriptor.id, card.$1.id);
    expect(catalog.changesPieces(completeSelection(_bakery), bakery), isTrue);
    final guide = cardOf(_guide) as SelectedEditorPresentation;
    expect(catalog.changesPieces(completeSelection(_guide), guide), isFalse);
  });

  test("what a type puts beside its card leaves the card as it is", () {
    skir.PresentationNode sign({skir.PresentationNode? body}) =>
        presentationNode(
          "sign",
          skir.PresentationElement.createPart(key: _besideIt, body: body),
        );
    final words = presentationText(
      "words",
      "Runs only sometimes".portableExpression,
    );
    final catalog = _catalog([
      _says(
        "card",
        _element,
        pieces: false,
        nodes: [
          presentationNode(
            "ground",
            skir.PresentationElement.createResourceGround(
              shape: skir.PresentationContainerShape.wrapPart(_shape),
              child: words,
            ),
          ),
          sign(),
        ],
      ),
      _says("signed", _shop, pieces: true, nodes: [sign(body: words)]),
      _says("shaped", _bakery, pieces: true, shape: _ticket),
    ]);

    bool changes(skir.TypeDefinitionId type) => catalog.changesPieces(
      completeSelection(type),
      catalog.selectPresentation(completeSelection(type), _role)
          as SelectedEditorPresentation,
    );
    expect(changes(_shop), isFalse);
    expect(changes(_bakery), isTrue);
  });
}

import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook_workspace/data/authoring/busy_page.dart";

final _area = exampleResource(": The sea sets the mood");
final _note = exampleResource("Ask the builders first");

/// Something people put on a page for each other, at (x, y, width, height).
final class Annotated {
  /// A tinted ground with [words] as its title.
  const Annotated.area(this.words, this.color, this.at) : carries = true;

  /// A sheet of paper that says [words].
  const Annotated.note(this.words, this.color, this.at) : carries = false;

  final bool carries;
  final String words;
  final Color color;
  final (int, int, int, int) at;
}

/// The [arrivalPage] of the example Realm with nothing on it but [annotations],
/// and with its entries when [entries] is true.
AuthoringDocument annotatedPage(
  List<Annotated> annotations, {
  bool entries = false,
}) {
  final edit = AuthoringEdit.fromDocument(ExampleRealm.document);
  final document = edit.toDocument();
  for (final id in document.relations.ownedBy(arrivalPage).toList()) {
    final kept =
        entries &&
        !document.catalog.isAuthoringOnly(document.resource(id)!.configuration);
    if (!kept) edit.delete(id);
  }
  final added = <skir.ResourceId>[];
  for (final (index, annotation) in annotations.indexed) {
    final id = skir.ResourceId(value: "element:annotated_$index");
    final (x, y, width, height) = annotation.at;
    skir.ValueLocation field(String name) =>
        skir.ValueLocation(resource: id, path: editorRootPath.field(name));
    edit
      ..create(id, blankOf(annotation.carries ? _area : _note))
      ..set(
        field(annotation.carries ? "name" : "text"),
        skir.DataValue.wrapStringValue(annotation.words),
      )
      ..set(
        field("color"),
        _colorLike(
          document.resource(_note)!.authoredField("color")!,
          annotation.color,
        ),
      )
      ..resizeGraphPlacement(id, width, height)
      ..moveGraphPlacement(id, x, y);
    added.add(id);
  }
  edit.linkDropped(
    skir.ValueLocation(
      resource: arrivalPage,
      path: editorRootPath.field("elements"),
    ),
    added,
  );
  return edit.toDocument();
}

skir.DataValue _colorLike(skir.DataValue written, Color color) {
  final value = skir.DataValue.wrapInteger("${color.toARGB32()}");
  return switch (written) {
    skir.DataValue_namedWrapper(value: final named) =>
      skir.DataValue.createNamed(actualType: named.actualType, payload: value),
    _ => value,
  };
}

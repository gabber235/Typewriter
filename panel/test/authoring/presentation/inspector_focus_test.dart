import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  testWidgets("focus goes into the editor of a value that is set here, and "
      "back to the value when it no longer is", (tester) async {
    final inspector = await _Inspector.show(tester);
    await inspector.focus(_prefix);

    await inspector.panel.press(LogicalKeyboardKey.enter);
    expect(_prefix, findsNothing);
    final editor = tester.widget<EditableText>(find.byType(EditableText));
    expect(editor.focusNode.hasPrimaryFocus, isTrue);

    await inspector.focus(_reset);
    await inspector.panel.press(LogicalKeyboardKey.enter);
    expect(_reset, findsNothing);
    expect(inspector.hasFocusOn(_prefix), isTrue);
  });

  for (final (name, control) in [
    ("link to the source", find.byIcon(Icons.arrow_outward_rounded)),
    ("list of sources", find.textContaining("more below that")),
  ]) {
    testWidgets("focus moves to the value when its $name goes", (tester) async {
      final inspector = await _Inspector.show(
        tester,
        (changed, sections) => [
          for (final section in sections)
            _withFields(section, [
              for (final field in section.fields)
                _field(field, [
                  if (!changed) ...field.layers,
                  field.layers.last,
                ]),
            ]),
        ],
      );
      await inspector.focus(control);

      await inspector.changeSubject();
      expect(control, findsNothing);
      expect(inspector.hasFocusOn(_prefix), isTrue);
    });
  }

  testWidgets("focus follows a field when its section moves, also while the "
      "new order is awaited", (tester) async {
    final answered = Completer<void>();
    final inspector = await _Inspector.show(tester, (changed, sections) {
      final other = skir.InspectorSection(
        id: skir.InspectorSectionId(
          part_: sections.single.id.part_,
          subjectType: typeUse("Speech"),
        ),
        writer: skir.InspectorWriter.configuration,
        sources: sections.single.sources,
        local: null,
        fields: [
          _field(sections.single.fields.single, [
            skir.InspectorLayer(
              at: null,
              value: textValue("Good day"),
              during: null,
              book: null,
              owner: null,
            ),
          ], name: "greeting"),
        ],
      );
      return changed ? [other, ...sections] : [...sections, other];
    }, answered.future);
    final greeting = _valueOf("Greeting");
    bool greetingIsFirst() =>
        tester.getTopLeft(greeting).dy < tester.getTopLeft(_prefix).dy;
    expect(greetingIsFirst(), isFalse);
    await inspector.focus(greeting);
    const usable = (
      tooltip: "Set Greeting here",
      focused: true,
      enabled: true,
      tappable: true,
    );
    expect(inspector.announced(greeting), usable);

    await inspector.changeSubject();
    expect(inspector.hasFocusOn(greeting), isTrue);
    expect(inspector.announced(greeting), (
      tooltip: "Set Greeting here",
      focused: true,
      enabled: false,
      tappable: false,
    ));
    await inspector.panel.press(LogicalKeyboardKey.enter);
    expect(find.byType(EditableText), findsNothing);

    answered.complete();
    await inspector.panel.settle();
    expect(greetingIsFirst(), isTrue);
    expect(inspector.hasFocusOn(greeting), isTrue);
    expect(inspector.announced(greeting), usable);
  });
}

final _prefix = _valueOf("Prefix");
final _reset = find.byIcon(Icons.restart_alt);

/// The value of [field] while it is set elsewhere, which pressing sets here.
Finder _valueOf(String field) => find.descendant(
  of: find.byTooltip("Set $field here"),
  matching: find.byType(Text),
);

typedef _Answer = List<skir.InspectorSection> Function(
  bool changed,
  List<skir.InspectorSection> sections,
);

/// The inspector of the fixture's message, whose answers a test can change.
final class _Inspector {
  _Inspector(this.panel, this.fixture, this.workspace);

  /// Shows the sections [answer] makes of the fixture's own. It is told
  /// whether the subject changed, and answers that after [changedAnswer].
  static Future<_Inspector> show(
    WidgetTester tester, [
    _Answer? answer,
    Future<void>? changedAnswer,
  ]) async {
    final fixture = InspectorFixture();
    final panel = await tester.pumpPanel([
      signedIn(ada, organization: acme),
      fixture,
    ]);
    final realm = panel.world.requireRealm;
    final inspector = _Inspector(panel, fixture, await panel.openEditing());
    if (answer != null) {
      final own = realm.answerInspection!;
      realm.answerInspection = (request) async {
        final changed = inspector._changed;
        final result = await own(request);
        if (changed) await changedAnswer;
        final value =
            (result as skir.InspectResourceResult_resolvedWrapper).value;
        return skir.InspectResourceResult.createResolved(
          revision: value.revision,
          sections: answer(changed, value.sections.toList()),
        );
      };
    }
    await panel.inspect(
      fixture.subject,
      inspector.workspace,
      openResource: (_) {},
    );
    await panel.settle();
    return inspector;
  }

  final PanelDriver panel;
  final InspectorFixture fixture;
  final RealmEditing workspace;
  var _changed = false;

  Future<void> focus(Finder control) async {
    Focus.of(panel.tester.element(control)).requestFocus();
    await panel.settle();
    expect(hasFocusOn(control), isTrue);
  }

  bool hasFocusOn(Finder control) =>
      Focus.of(panel.tester.element(control)).hasPrimaryFocus;

  /// What a screen reader is told of the button [control] shows.
  ({String tooltip, bool focused, bool enabled, bool tappable}) announced(
    Finder control,
  ) {
    final node = panel.tester.getSemantics(control);
    return (
      tooltip: node.getSemanticsData().tooltip,
      focused: node.isFocused,
      enabled: node.isEnabled,
      tappable: node.isTappable,
    );
  }

  /// An edit elsewhere, after which the Realm answers anew.
  Future<void> changeSubject() async {
    _changed = true;
    workspace
        .edit(
          label: "Rename",
          policy: EditorCommitPolicy.applyResource,
          apply: (edit) => edit.set(
            valueAt(fixture.subject, ["title"]),
            textValue("Past the gate"),
          ),
        )
        .requireAccepted();
    await panel.settle();
  }
}

skir.InspectorSection _withFields(
  skir.InspectorSection section,
  List<skir.InspectorField> fields,
) => skir.InspectorSection(
  id: section.id,
  writer: section.writer,
  sources: section.sources,
  local: section.local,
  fields: fields,
);

/// [field] with [layers], whose inherited value cannot be pinned.
skir.InspectorField _field(
  skir.InspectorField field,
  List<skir.InspectorLayer> layers, {
  String? name,
}) => skir.InspectorField(
  path: name == null ? field.path : editorRootPath.field(name),
  type: field.type,
  expandable: false,
  canPin: false,
  layers: layers,
);

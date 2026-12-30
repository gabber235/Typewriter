import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  testWidgets("pinning a value and resetting it keeps focus on its row", (
    tester,
  ) async {
    final inspector = await _Inspector.show(tester);
    await inspector.focus(_pin);

    await inspector.panel.press(LogicalKeyboardKey.enter);
    expect(find.text("Set here"), findsOneWidget);
    expect(inspector.hasFocusOn(_reset), isTrue);

    await inspector.panel.press(LogicalKeyboardKey.enter);
    expect(find.text("Set here"), findsNothing);
    expect(inspector.hasFocusOn(_pin), isTrue);
  });

  testWidgets("focus stays on editing a value while the control before it "
      "comes and goes", (tester) async {
    final inspector = await _Inspector.show(
      tester,
      (_, sections) => [
        for (final section in sections)
          _withFields(section, [
            for (final field in section.fields)
              _field(field, field.layers.toList()),
          ]),
      ],
    );
    expect(_pin, findsNothing);
    await inspector.focus(_edit);

    await inspector.panel.press(LogicalKeyboardKey.enter);
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(EditableText),
      ),
      "Beware",
    );
    await inspector.panel.tapOn(find.text("Set it here"));
    expect(find.text("Beware"), findsOneWidget);
    expect(inspector.hasFocusOn(_edit), isTrue);

    await inspector.focus(_reset);
    await inspector.panel.press(LogicalKeyboardKey.enter);
    expect(_reset, findsNothing);
    expect(inspector.hasFocusOn(_edit), isTrue);
  });

  for (final (name, control) in [
    ("link to the source", find.byIcon(Icons.arrow_outward_rounded)),
    ("list of sources", find.textContaining("other value")),
  ]) {
    testWidgets("focus moves to editing the value when its $name goes", (
      tester,
    ) async {
      final inspector = await _Inspector.show(
        tester,
        (changed, sections) => [
          for (final section in sections)
            _withFields(section, [
              for (final field in section.fields)
                _field(field, field.layers.skip(changed ? 1 : 0).toList()),
            ]),
        ],
      );
      await inspector.focus(control);

      await inspector.changeSubject();
      expect(find.text("The standard value"), findsOneWidget);
      expect(control, findsNothing);
      expect(inspector.hasFocusOn(_edit), isTrue);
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
            ),
          ], name: "greeting"),
        ],
      );
      return changed ? [other, ...sections] : [...sections, other];
    }, answered.future);
    final greeting = _iconOf("Set Greeting here");
    final prefix = _iconOf("Set Prefix here");
    bool greetingIsFirst() =>
        tester.getTopLeft(greeting).dy < tester.getTopLeft(prefix).dy;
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
    expect(find.byType(AlertDialog), findsNothing);

    answered.complete();
    await inspector.panel.settle();
    expect(greetingIsFirst(), isTrue);
    expect(inspector.hasFocusOn(greeting), isTrue);
    expect(inspector.announced(greeting), usable);
  });
}

final _pin = find.byIcon(Icons.push_pin_outlined);
final _reset = find.byIcon(Icons.restart_alt);
final _edit = find.byIcon(Icons.edit_outlined);

Finder _iconOf(String tooltip) =>
    find.descendant(of: find.byTooltip(tooltip), matching: find.byType(Icon));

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
    await panel.showAbove(
      Scaffold(
        body: SingleChildScrollView(
          child: AuthoredResourceInspection(
            resource: fixture.subject,
            workspace: inspector.workspace,
            commands: realm.commands,
            commitPolicy: EditorCommitPolicy.applyResource,
            openResource: (_) {},
          ),
        ),
      ),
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

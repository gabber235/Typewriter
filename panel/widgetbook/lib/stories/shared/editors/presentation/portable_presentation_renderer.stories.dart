import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";
import "package:widgetbook_workspace/support/story_groups.dart";
import "package:widgetbook_workspace/support/switchboard.dart";

import "formula_switch.stories.dart";

@widgetbook.UseCase(
  name: "Lists and maps",
  type: PortablePresentationRenderer,
  path: "Inspector/Fields",
)
Widget collectionPresentationUseCase(BuildContext context) {
  const examples = {
    "Text list": CollectionEditorExample.textList,
    "Text set": CollectionEditorExample.textSet,
    "Scalar map": CollectionEditorExample.scalarMap,
    "Authored step headers": CollectionEditorExample.authoredSteps,
    "Generated step headers": CollectionEditorExample.fallbackSteps,
    "Structured map values": CollectionEditorExample.structuredMap,
    "Nested lists": CollectionEditorExample.nestedLists,
    "Unfinished steps": CollectionEditorExample.unfinishedSteps,
    "Direct resource links": CollectionEditorExample.directLinks,
    "Direct resource links, one removed": CollectionEditorExample.removedLink,
  };
  final example =
      examples[context.knobs.object.dropdown(
        label: "Example",
        options: [...examples.keys, "Values that can be a formula"],
        initialOption: examples.keys.first,
      )];
  if (example == null) {
    const rows = "In the rows of a list";
    final stand = context.knobs.object.segmented(
      label: "They stand",
      options: const ["In fields", rows],
      initialOption: "In fields",
    );
    return stand == rows
        ? formulaRowsUseCase(context)
        : formulaSwitchUseCase(context);
  }
  return Story(
    const [],
    at: PanelLocation.component(
      _Scrolling(
        width: 400,
        child: _CollectionPresentation(
          example: example,
          longTitles: context.knobs.boolean(label: "Long titles"),
          empty: context.knobs.boolean(label: "Empty"),
          readOnly: context.knobs.boolean(label: "Read only"),
          enabled: context.knobs.boolean(label: "Enabled", initialValue: true),
        ),
      ),
    ),
  );
}

class _CollectionPresentation extends HookWidget {
  const _CollectionPresentation({
    required this.example,
    required this.longTitles,
    required this.empty,
    required this.readOnly,
    required this.enabled,
  });

  final CollectionEditorExample example;
  final bool longTitles;
  final bool empty;
  final bool readOnly;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final scenario = useMemoized(
      () => CollectionEditorScenario(
        example: example,
        longTitles: longTitles,
        empty: empty,
      ),
      [example, longTitles, empty],
    );
    useEffect(() => scenario.dispose, [scenario]);
    return CollectionEditorScenarioView(
      scenario: scenario,
      readOnly: readOnly,
      enabled: enabled,
    );
  }
}

/// A kind of entry says once how its fields look, and every kind based on it
/// takes that over. Each example changes one thing and keeps the rest.
@widgetbook.UseCase(
  name: "What a kind takes over from another",
  type: PortablePresentationRenderer,
  path: "Inspector/Layout and text",
)
Widget inheritedLooksUseCase(BuildContext context) => Story(
  const [],
  at: PanelLocation.component(
    StoryGroups(
      width: 1040,
      groups: [
        StoryGroup(
          "Every entry has a name, and says once how its field looks. A quest "
          "action is an entry with a message, so it gets that field for free.",
          [
            _WaysToTakeOver([
              for (final (told, variant) in const [
                ("It changes nothing", InheritedFieldVariant.inherited),
                ("It renames the field", InheritedFieldVariant.localLabel),
                ("It brings its own", InheritedFieldVariant.explicitControl),
                ("It turns all off", InheritedFieldVariant.disabled),
              ])
                (told, _InheritedFieldPresentation(variant: variant)),
            ]),
          ],
          stacked: true,
        ),
        StoryGroup(
          "A whole inspector works the same way: an entry has a heading and "
          "details, and a message decides what it does with them.",
          [
            _WaysToTakeOver([
              for (final (told, variant) in const [
                (
                  "It puts them in its own order",
                  InheritedInspectorLayoutVariant.childOrder,
                ),
                (
                  "It leaves out the heading",
                  InheritedInspectorLayoutVariant.excludedHeading,
                ),
                (
                  "It replaces the details",
                  InheritedInspectorLayoutVariant.replacedDetails,
                ),
              ])
                (told, _InheritedInspectorLayout(variant: variant)),
            ]),
          ],
          stacked: true,
        ),
      ],
    ),
  ),
);

/// Ways to take a look over, side by side below what each does.
class _WaysToTakeOver extends StatelessWidget {
  const _WaysToTakeOver(this.ways);

  final List<(String, Widget)> ways;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: context.spacing.space3,
    children: [
      for (final (told, shown) in ways)
        Expanded(
          child: Block(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: context.spacing.space4,
              children: [
                SectionTitle(title: told),
                shown,
              ],
            ),
          ),
        ),
    ],
  );
}

class _InheritedFieldPresentation extends HookWidget {
  const _InheritedFieldPresentation({required this.variant});

  final InheritedFieldVariant variant;

  @override
  Widget build(BuildContext context) {
    final scenario = useMemoized(
      () => InheritedFieldPresentationScenario(variant: variant),
      [variant],
    );
    useEffect(() => scenario.dispose, [scenario]);
    return PortablePresentationRenderer(host: scenario.host);
  }
}

class _InheritedInspectorLayout extends HookWidget {
  const _InheritedInspectorLayout({required this.variant});

  final InheritedInspectorLayoutVariant variant;

  @override
  Widget build(BuildContext context) {
    final scenario = useMemoized(
      () => InheritedInspectorLayoutScenario(variant: variant),
      [variant],
    );
    useEffect(() => scenario.dispose, [scenario]);
    return PortablePresentationRenderer(host: scenario.host);
  }
}

/// A quest form whose title is too short, in every way the problem can show:
/// how bad it is, where it belongs, and what hides its field. Write a longer
/// title and it goes. A heading counts what was found below it.
@widgetbook.UseCase(
  name: "Problems on a field",
  type: PortableDiagnosticFrame,
  path: "Inspector/Problems and conflicts",
)
Widget portableFieldValidationUseCase(BuildContext context) => Story(
  const [],
  at: PanelLocation.component(
    StoryGroups(
      width: 1040,
      groups: [
        _questForms("An error, a warning, and something to know", const [
          _QuestFormDiagnostics(),
          _QuestFormDiagnostics(severity: skir.DiagnosticSeverity.warning),
          _QuestFormDiagnostics(severity: skir.DiagnosticSeverity.information),
        ]),
        _questForms("While the quest is folded", const [
          _QuestFormDiagnostics(collapsed: true),
        ]),
        _questForms("Read only", const [_QuestFormDiagnostics(readOnly: true)]),
        _questForms("About the whole form", const [
          _QuestFormDiagnostics(general: true),
        ]),
        _questForms("About what it is of, whose heading tells it", const [
          _QuestFormDiagnostics(
            general: true,
            owner: PortableDiagnosticFallback.resource,
          ),
        ]),
        _questForms("On a page, and as a search result", const [
          _QuestFormDiagnostics(role: skir.PresentationRole.workspace),
          _QuestFormDiagnostics(
            role: skir.PresentationRole.resourceSearchResult,
          ),
        ]),
        StoryGroup("How a heading counts them", [
          Switched(
            states: _counted.keys.toList(),
            builder: (context, state) {
              final MapEntry(key: name, value: severities) = _counted.entries
                  .elementAt(state);
              return ResourceIssueBadge(
                issues: [for (final severity in severities) _issue(severity)],
                checking: name == "Checking",
                unavailable: name == "Unavailable",
              );
            },
          ),
        ]),
      ],
    ),
  ),
);

/// What the badge of a heading counts, by the name of the state.
final _counted = {
  "One error": const [skir.DiagnosticSeverity.error],
  "Warnings": List.filled(2, skir.DiagnosticSeverity.warning),
  "Many": [
    ...List.filled(6, skir.DiagnosticSeverity.error),
    ...List.filled(6, skir.DiagnosticSeverity.warning),
  ],
  "Checking": const <skir.DiagnosticSeverity>[],
  "Unavailable": const <skir.DiagnosticSeverity>[],
};

ResourceIssue _issue(skir.DiagnosticSeverity severity) => ResourceIssue(
  current: true,
  diagnostic: PortablePresentationDiagnostic(
    code: "unfinished_value",
    message: "A required value is unfinished.",
    severity: severity,
    targets: [
      PortableDiagnosticTarget.value(
        skir.ValueLocation(
          resource: skir.ResourceId(value: "page:harbor"),
          path: editorRootPath.field("name"),
        ),
      ),
    ],
  ),
);

/// Quest [forms] to compare, as wide as an inspector.
StoryGroup _questForms(String title, List<Widget> forms) => StoryGroup(title, [
  for (final form in forms) SizedBox(width: 320, child: form),
]);

class _QuestFormDiagnostics extends HookWidget {
  const _QuestFormDiagnostics({
    this.severity = skir.DiagnosticSeverity.error,
    this.role = skir.PresentationRole.inspector,
    this.owner = PortableDiagnosticFallback.presentation,
    this.general = false,
    this.readOnly = false,
    this.collapsed = false,
  });

  final skir.DiagnosticSeverity severity;
  final skir.PresentationRole role;
  final PortableDiagnosticFallback owner;
  final bool general;
  final bool readOnly;
  final bool collapsed;

  @override
  Widget build(BuildContext context) {
    final host = useMemoized(
      () => _QuestFormHost(
        severity: severity,
        role: role,
        owner: owner,
        general: general,
        readOnly: readOnly,
        collapsed: collapsed,
      ),
      [severity, role, owner, general, readOnly, collapsed],
    );
    useEffect(() => host.dispose, [host]);
    return PortablePresentationRenderer(host: host);
  }
}

/// Holds a quest title and its objective count, refusing titles shorter than
/// three characters the way a realm validator would.
class _QuestFormHost extends ChangeNotifier
    implements PortablePresentationHost {
  _QuestFormHost({
    required this.severity,
    required this.role,
    required this.owner,
    required this.general,
    required this.readOnly,
    required this.collapsed,
  }) {
    _diagnostics = [_shortTitle];
  }

  final skir.DiagnosticSeverity severity;
  final skir.PresentationRole role;
  final PortableDiagnosticFallback owner;
  final bool general;
  final bool collapsed;

  @override
  final bool readOnly;

  final Map<skir.ExpressionBindingId, skir.DataValue> _values = {
    _title: skir.DataValue.wrapStringValue("Go"),
    _objectives: skir.DataValue.wrapInteger("3"),
  };
  List<PortablePresentationDiagnostic> _diagnostics = const [];

  PortablePresentationDiagnostic get _shortTitle =>
      PortablePresentationDiagnostic(
        code: "quest_title",
        message: "Use at least three characters",
        severity: severity,
        targets: general
            ? const []
            : [
                PortableDiagnosticTarget.binding(
                  skir.BindingRef(bindingId: _title, path: editorRootPath),
                ),
              ],
      );

  @override
  PortablePresentationCapabilities get capabilities =>
      const PortablePresentationCapabilities();

  @override
  bool get enabled => true;

  @override
  PortablePresentationDocument get document => PortablePresentationDocument(
    catalog: CheckedEditorCatalog(skir.EditorCatalog.defaultInstance),
    root: _questForm(expanded: !collapsed),
    bindings: {
      _title: PortablePresentationBinding(
        schema: PortablePresentationBindingSchema.complete(_textType),
        value: _values[_title]!,
        editable: true,
      ),
      _objectives: PortablePresentationBinding(
        schema: PortablePresentationBindingSchema.complete(_integerType),
        value: _values[_objectives]!,
        editable: true,
      ),
    },
    budget: skir.EvaluationBudget(maxSteps: 1000, maxCollectionItems: 1000),
    role: role,
    diagnostics: _diagnostics,
    diagnosticFallback: owner,
  );

  @override
  EditControl? commitControl(
    skir.BindingRef reference, {
    required PortableInvocationContext context,
  }) => null;

  @override
  Future<PortablePresentationWriteResult> execute(
    skir.EditorAction editorAction, {
    required PortableInvocationContext context,
  }) async => const PortablePresentationWriteResult.applied();

  @override
  skir.TypeUse? expectedType(
    skir.BindingRef reference, {
    required PortableInvocationContext context,
  }) => switch (reference.bindingId) {
    final value when value == _title => _textType,
    final value when value == _objectives => _integerType,
    _ => null,
  };

  @override
  skir.ValueLocation? location(
    skir.BindingRef reference, {
    required PortableInvocationContext context,
  }) => null;

  @override
  skir.DataValue? read(
    skir.BindingRef reference, {
    required PortableInvocationContext context,
  }) => reference.path.segments.isEmpty ? _values[reference.bindingId] : null;

  @override
  Future<PortablePresentationWriteResult> write(
    skir.BindingRef reference,
    skir.DataValue value, {
    required PortableInvocationContext context,
  }) async {
    if (reference.bindingId == _title) {
      if (value case skir.DataValue_stringValueWrapper(value: final text)
          when text.length < 3) {
        return PortablePresentationWriteResult.rejected([_shortTitle]);
      }
    }
    _values[reference.bindingId] = value;
    _diagnostics = const [];
    notifyListeners();
    return const PortablePresentationWriteResult.applied();
  }
}

final _title = skir.ExpressionBindingId(value: "title");
final _objectives = skir.ExpressionBindingId(value: "objectives");
final _textType = skir.TypeUse.wrapScalar(skir.ScalarKind.text);
final _integerType = skir.TypeUse.wrapScalar(
  skir.ScalarKind.createInteger(width: skir.IntegerWidth.signedThirtyTwo),
);

skir.PresentationNode _questForm({required bool expanded}) =>
    skir.PresentationNode(
      nodeId: "quest",
      properties: skir.PresentationProperties.defaultInstance,
      element: skir.PresentationElement.wrapChildren(
        skir.ChildrenElement.createColumn(
          children: [
            skir.AxisChild.wrapFixed(
              presentationNode(
                "title",
                skir.PresentationElement.createTextInput(
                  control: _control(_title, "Title"),
                  content:
                      (skir.InputContent.mutable()
                            ..placeholder = textLiteral("Find the lantern"))
                          .toFrozen(),
                  appearance: null,
                  entry: null,
                  mappings: null,
                  options: skir.TextEditingOptions.defaultInstance,
                ),
              ),
            ),
            skir.AxisChild.wrapFixed(
              presentationNode(
                "objectives",
                skir.PresentationElement.wrapNumericInput(
                  (skir.NumericControl.mutable()
                        ..control = _control(_objectives, "Objectives"))
                      .toFrozen(),
                ),
              ),
            ),
          ],
          layout: skir.AxisChildrenLayout(
            joined: false,
            clipOverflow: false,
            spacing: 16,
            mainAxisAlignment: skir.MainAxisAlignment.start,
            crossAxisAlignment: skir.CrossAxisAlignment.stretch,
          ),
        ),
      ),
      header: skir.PresentationHeader(
        binding: skir.BindingRef(bindingId: _title, path: editorRootPath),
        title: skir.PresentationHeaderTitle.wrapText(textLiteral("Quest")),
        description: textLiteral("The Lost Village"),
        initiallyExpanded: expanded,
        items: const [],
        headerPadding: null,
        contentPadding: null,
      ),
    );

skir.BoundControl _control(skir.ExpressionBindingId binding, String label) =>
    skir.BoundControl(
      formulaChoice: null,
      binding: skir.BindingRef(bindingId: binding, path: editorRootPath),
      label: textLiteral(label),
      description: null,
      prefix: null,
      semanticLabel: null,
    );

/// Scrolls [child] at [width], the way an inspector column holds a form.
class _Scrolling extends StatelessWidget {
  const _Scrolling({required this.width, required this.child});

  final double width;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: SizedBox(width: width, child: child),
    );
  }
}

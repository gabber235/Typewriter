import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";
import "package:widgetbook_workspace/support/switchboard.dart";

final _issues = {
  "One error": [_issue(skir.DiagnosticSeverity.error)],
  "Warnings": [
    for (var index = 0; index < 2; index++)
      _issue(skir.DiagnosticSeverity.warning),
  ],
  "Many": [
    for (var index = 0; index < 12; index++)
      _issue(
        index.isEven
            ? skir.DiagnosticSeverity.error
            : skir.DiagnosticSeverity.warning,
      ),
  ],
  "Checking": const <ResourceIssue>[],
  "Unavailable": const <ResourceIssue>[],
};

/// The problems found on a resource. Press the buttons below to see one state
/// become the other.
@widgetbook.UseCase(
  name: "Issue badge",
  type: ResourceIssueBadge,
  path: "Inspector/Problems and conflicts",
)
Widget resourceIssueBadgeStory(BuildContext context) => Story(
  const [],
  at: PanelLocation.component(
    Switched(
      states: _issues.keys.toList(),
      builder: (context, state) {
        final MapEntry(key: name, value: issues) = _issues.entries.elementAt(
          state,
        );
        return ResourceIssueBadge(
          issues: issues,
          checking: name == "Checking",
          unavailable: name == "Unavailable",
        );
      },
    ),
  ),
);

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
          path: skir.ValuePath(
            segments: [skir.PathSegment.createField(name: "name")],
          ),
        ),
      ),
    ],
  ),
);

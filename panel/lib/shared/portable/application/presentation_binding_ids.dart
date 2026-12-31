import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;

final configuredValueBindingId = skir.ExpressionBindingId(
  value: "configured_value",
);

final presentationSubjectIdentifierBindingId = skir.ExpressionBindingId(
  value: "presentation.subject.identifier",
);

/// The evaluated display of the presented resource, bound wherever the
/// subject identifier is. Generated resource presentation scopes read it as
/// `appearance`.
final presentationSubjectAppearanceBindingId = skir.ExpressionBindingId(
  value: "presentation.subject.appearance",
);

/// What the X-ray knows of a resource at one moment, for the words its type
/// says with it.
final xraySightBindingId = skir.ExpressionBindingId(
  value: "presentation.xray.sight",
);

/// All that the X-ray tells about a resource, for the card that a person gets
/// by pointing at it.
final xrayStoryBindingId = skir.ExpressionBindingId(
  value: "presentation.xray.story",
);

/// `Resource`, which every resource type names as its parent, though no catalog
/// publishes it. What any type can tell about itself belongs to it.
final anyResourceTypeRef = skir.TypeDefinitionId(
  typeId: skir.TypeId.createQualified(
    namespace: "kotlin",
    name: "com.typewritermc.types.Resource",
  ),
  revision: 1,
);

/// Mirrors `About.summary` in
/// services/sdk/typewriter-api/src/main/kotlin/com/typewritermc/presentation:
/// the one line that tells what a resource does.
final aboutSummaryId = skir.PresentationPartId(
  owner: anyResourceTypeRef,
  name: "summary",
);

/// The host selection count, as presentations built in the panel declare it.
/// The binding name is local to those presentations; hosts fill it through
/// the declared source.
final panelSelectionCountInput = skir.PresentationContextInput(
  binding: skir.BindingDeclaration(
    id: skir.ExpressionBindingId(value: "context:panel.selection_count"),
    type: skir.TypeTemplate.wrapScalar(
      skir.ScalarKind.createInteger(width: skir.IntegerWidth.signedThirtyTwo),
    ),
  ),
  source: skir.PresentationContextSource.wrapHost(
    skir.HostContextInput.selectionCount,
  ),
);

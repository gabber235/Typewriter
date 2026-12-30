import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// What a type says about itself in the X-ray. Mirrors `XRay` in
/// services/sdk/typewriter-api/src/main/kotlin/com/typewritermc/presentation.
enum XRaySaying {
  now,
  otherwise,
  happened,
  history;

  skir.PresentationPartId get id =>
      skir.PresentationPartId(owner: anyResourceTypeRef, name: "xray.$name");
}

/// The words are short, so this only bounds a pathological expression.
final _budget = skir.EvaluationBudget(maxSteps: 2048, maxCollectionItems: 256);

extension XRayMeaningCatalog on CheckedEditorCatalog {
  /// What the nearest type of [record] says for [saying] about [sight], or why
  /// that cannot be told. Null where it says nothing.
  String? xrayMeaning(
    skir.AuthoringRecord record,
    XRaySaying saying,
    skir.XRaySight sight,
  ) {
    final given = partValue(
      record.configuration,
      saying.id,
      skir.PresentationRole.xray,
    );
    if (given.problem case final problem?) return problem;
    final value = given.value;
    if (value is! skir.PresentationPartValue_expressionWrapper) return null;
    final said = PortableExpressionEvaluator.located(
      {
        configuredValueBindingId: subjectBindingOf(record),
        presentationSubjectAppearanceBindingId: appearanceOf(record)
            .toExpressionBinding(),
        xraySightBindingId: PortableExpressionBinding(
          value: canonicalReadModels.project(
            sight,
            skir.XRaySight.serializer.typeDescriptor,
            const [],
            () {},
            (_) {},
          ),
          schema: CompletePortablePresentationBinding(
            skir.TypeUse.wrapNamed(
              canonicalReadModels.useOf(
                skir.XRaySight.serializer.typeDescriptor,
              ),
            ),
          ),
        ),
      },
      budget: _budget,
      queries: PortableExpressionQueries(catalog: this),
      subject: record.configuration,
    ).evaluate(value.value);
    final words = switch (said) {
      PortableExpressionAvailable(:final value) => value.authoredString,
      PortableExpressionFailed(:final message) => message,
      _ => null,
    };
    return words == null || words.trim().isEmpty ? null : words;
  }
}

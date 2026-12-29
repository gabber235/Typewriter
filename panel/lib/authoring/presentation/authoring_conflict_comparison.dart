import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// Compares complete conflict evidence without owning or changing editing work.
final class AuthoringConflictComparison extends HookWidget {
  const AuthoringConflictComparison({
    required this.review,
    required this.onUseSaved,
    this.onKeepMine,
    this.enabled = true,
    this.onResolved,
    super.key,
  });
  final AuthoringConflictReview review;
  final bool enabled;
  final EditStageResult Function()? onKeepMine;
  final EditStageResult Function() onUseSaved;
  final VoidCallback? onResolved;
  @override
  Widget build(BuildContext context) {
    final status = useState<String?>(null);
    void resolve(EditStageResult Function() action) {
      final result = action();
      if (result case EditStageRejected(:final message)) {
        status.value = message;
      } else {
        onResolved?.call();
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      spacing: context.spacing.space4,
      children: [
        Text(
          review.evidence.facts.isEmpty
              ? "The saved values are back to what you started from."
              : "This was saved elsewhere while you were changing it. Choose "
                    "which values stay.",
        ),
        for (final fact in review.comparisonFacts) _fact(context, fact),
        if (review.unavailableReason case final reason?)
          Text(reason, style: _wrong(context)),
        if (status.value case final message?)
          Semantics(
            liveRegion: true,
            child: Text(message, style: _wrong(context)),
          ),
        Wrap(
          alignment: WrapAlignment.end,
          spacing: context.spacing.space2,
          runSpacing: context.spacing.space2,
          children: [
            Button(
              label: "Use saved",
              strength: ButtonStrength.plain,
              onPressed: enabled ? () => resolve(onUseSaved) : null,
            ),
            Button(
              label: "Keep mine",
              strength: ButtonStrength.solid,
              onPressed: !enabled || onKeepMine == null
                  ? null
                  : () => resolve(onKeepMine!),
            ),
          ],
        ),
      ],
    );
  }

  TextStyle? _wrong(BuildContext context) => context.theme.textTheme.bodyMedium
      ?.copyWith(color: context.colors.contentDanger);

  Widget _fact(BuildContext context, skir.EditExpectation fact) {
    final mine = review.proposal.facts.observe(fact).describe(review.proposal);
    final saved = review.saved.facts.observe(fact).describe(review.saved);
    final before = fact.describe(review.original);
    final values = [
      _Side(label: "Yours", value: mine),
      _Side(label: "Saved now", value: saved),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: context.spacing.space2,
      children: [
        Text(
          fact.label(review.saved),
          style: context.theme.textTheme.titleSmall,
        ),
        LayoutBuilder(
          builder: (context, constraints) => constraints.maxWidth < 420
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: context.spacing.space2,
                  children: values,
                )
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: context.spacing.space2,
                  children: [
                    for (final value in values) Expanded(child: value),
                  ],
                ),
        ),
        Text(
          "Before: $before",
          style: context.theme.textTheme.bodySmall?.copyWith(
            color: Surface.secondaryForegroundOf(context),
          ),
        ),
      ],
    );
  }
}

/// One of the two values a person chooses between.
class _Side extends StatelessWidget {
  const _Side({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: context.spacing.space1,
    children: [
      Text(label, style: context.theme.textTheme.labelMedium),
      Well(
        reacts: false,
        child: Padding(
          padding: EdgeInsets.all(context.spacing.space3),
          child: SelectableText(value),
        ),
      ),
    ],
  );
}

extension _ConflictFactDisplay on skir.EditExpectation {
  String label(AuthoringDocument document) => switch (this) {
    skir.EditExpectation_valueWrapper(:final value) => _at(value.at, document),
    skir.EditExpectation_configurationWrapper(:final value) =>
      "Kind of ${_at(value.at, document)}",
    skir.EditExpectation_resourceWrapper(:final value) => value.id.label(
      document,
    ),
    skir.EditExpectation_existsWrapper(:final value) =>
      value.at.path.segments.isEmpty
          ? value.at.resource.label(document)
          : _at(value.at, document),
    skir.EditExpectation_resourceIdsWrapper() => "What exists",
    skir.EditExpectation_linksWrapper(:final value) =>
      "Links of ${value.resource.label(document)}",
    skir.EditExpectation_typesWrapper(:final value) =>
      "Kinds of ${value.resource.label(document)}",
    _ => "Something else",
  };

  String _at(skir.ValueLocation at, AuthoringDocument document) =>
      [at.resource.label(document), ?at.path.inWords.nullIfEmpty].join(", ");

  String describe(AuthoringDocument document) => switch (this) {
    skir.EditExpectation_valueWrapper(:final value) =>
      value.expected?.describe(document, type: document.typeAt(value.at)) ??
          "Not there",
    skir.EditExpectation_configurationWrapper(:final value) =>
      value.expected == null
          ? "Not there"
          : document.catalog.typeSelectionName(
              value.expected!,
              nameOf: document.nameOf,
            ),
    skir.EditExpectation_resourceWrapper(:final value) =>
      value.expected == null
          ? "Not there"
          : "${document.catalog.typeSelectionName(value.expected!.configuration, nameOf: document.nameOf)}: ${value.expected!.fields.map((field) => '${field.name}: ${field.value.describe(document)}').join(', ')}",
    skir.EditExpectation_existsWrapper(:final value) =>
      value.expected ? "There" : "Not there",
    skir.EditExpectation_resourceIdsWrapper(:final value) =>
      value.isEmpty
          ? "Nothing"
          : value.map((id) => id.label(document)).join(", "),
    skir.EditExpectation_linksWrapper(:final value) =>
      value.expected.isEmpty
          ? "No links"
          : value.expected
                .map(
                  (link) =>
                      "${link.first.label(document)} to ${link.second.label(document)}",
                )
                .join("\n"),
    skir.EditExpectation_typesWrapper(:final value) =>
      value.expected.isEmpty
          ? "None"
          : value.expected
                .map((type) => document.catalog.typeDefinitionName(type.id))
                .join(", "),
    _ => "Cannot be shown",
  };
}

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

    final facts = review.comparisonFacts;
    final subjects = {for (final fact in facts) fact.subject(review.saved)};
    String label(skir.EditExpectation fact) =>
        [
          if (subjects.length > 1) fact.subject(review.saved),
          fact.part,
        ].nonNulls.join(", ").nullIfEmpty ??
        "All of it";
    final sides = [
      _Side(
        title: "Yours",
        values: [
          for (final fact in facts)
            _SideValue(
              label: label(fact),
              value: review.proposal.facts
                  .observe(fact)
                  .describe(review.proposal),
              before: fact.describe(review.original),
            ),
        ],
        choose: Button(
          label: "Keep mine",
          strength: ButtonStrength.solid,
          onPressed: !enabled || onKeepMine == null
              ? null
              : () => resolve(onKeepMine!),
        ),
      ),
      _Side(
        title: "Saved now",
        values: [
          for (final fact in facts)
            _SideValue(
              label: label(fact),
              value: review.saved.facts.observe(fact).describe(review.saved),
              before: fact.describe(review.original),
            ),
        ],
        choose: Button(
          label: "Use saved",
          onPressed: enabled ? () => resolve(onUseSaved) : null,
        ),
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      spacing: context.spacing.space4,
      children: [
        Text(
          review.evidence.facts.isEmpty
              ? "The saved values are back to what you started from."
              : subjects.length == 1
              ? "Someone else saved ${subjects.single} while you were "
                    "changing it. Which one stays?"
              : "Someone else saved this while you were changing it. Which one "
                    "stays?",
          style: context.theme.textTheme.bodyMedium?.copyWith(
            color: Surface.secondaryForegroundOf(context),
          ),
        ),
        if (review.unavailableReason case final reason?)
          Text(reason, style: _wrong(context)),
        if (status.value case final message?)
          Semantics(
            liveRegion: true,
            child: Text(message, style: _wrong(context)),
          ),
        LayoutBuilder(
          builder: (context, constraints) =>
              _SidesToChoose(sides, beside: constraints.maxWidth >= 420),
        ),
      ],
    );
  }

  TextStyle? _wrong(BuildContext context) => context.theme.textTheme.bodyMedium
      ?.copyWith(color: context.colors.contentDanger);
}

/// One of the two versions a person chooses between.
final class _Side {
  const _Side({
    required this.title,
    required this.values,
    required this.choose,
  });

  final String title;
  final List<Widget> values;
  final Widget choose;
}

/// Lays the versions side by side, each on a card that ends in the button that
/// takes it. The same value stands at the same height in both.
class _SidesToChoose extends StatelessWidget {
  const _SidesToChoose(this.sides, {required this.beside});

  final List<_Side> sides;
  final bool beside;

  @override
  Widget build(BuildContext context) {
    final spacing = context.spacing;
    final card = BoxDecoration(
      color: context.colors.surfaceEmphasized,
      borderRadius: context.shapes.mediumBorderRadius,
    );
    Widget title(_Side side) =>
        Text(side.title, style: context.theme.textTheme.titleMedium);
    if (!beside) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: spacing.space3,
        children: [
          for (final side in sides)
            DecoratedBox(
              decoration: card,
              child: Padding(
                padding: EdgeInsets.all(spacing.space4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: spacing.space3,
                  children: [title(side), ...side.values, side.choose],
                ),
              ),
            ),
        ],
      );
    }
    TableRow row(Widget Function(_Side side) cell, {double below = 0}) =>
        TableRow(
          children: [
            for (final (index, side) in sides.indexed)
              Padding(
                // Both columns give up half of the room between the cards.
                padding: EdgeInsets.fromLTRB(
                  spacing.space4 + (index == 0 ? 0 : spacing.space3 / 2),
                  0,
                  spacing.space4 +
                      (index == sides.length - 1 ? 0 : spacing.space3 / 2),
                  below,
                ),
                child: cell(side),
              ),
          ],
        );
    return Stack(
      children: [
        Positioned.fill(
          child: Row(
            spacing: spacing.space3,
            children: [
              for (final _ in sides)
                Expanded(
                  child: DecoratedBox(
                    decoration: card,
                    child: const SizedBox.expand(),
                  ),
                ),
            ],
          ),
        ),
        Padding(
          padding: EdgeInsets.symmetric(vertical: spacing.space4),
          child: Table(
            children: [
              row(title, below: spacing.space3),
              for (final index in Iterable<int>.generate(
                sides.first.values.length,
              ))
                row((side) => side.values[index], below: spacing.space3),
              row(
                (side) => Padding(
                  padding: EdgeInsets.only(top: spacing.space1),
                  child: side.choose,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// A value of one version. The words that are new since [before] stand out.
class _SideValue extends StatelessWidget {
  const _SideValue({
    required this.label,
    required this.value,
    required this.before,
  });

  final String label;
  final String value;
  final String before;

  @override
  Widget build(BuildContext context) {
    final texts = context.theme.textTheme;
    final quiet = Surface.secondaryForegroundOf(context);
    final (start, changed, end) = value.newSince(before);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: context.spacing.space1,
      children: [
        Text(label, style: texts.labelMedium?.copyWith(color: quiet)),
        SelectableText.rich(
          TextSpan(
            style: texts.bodyLarge,
            children: [
              TextSpan(text: start),
              TextSpan(
                text: changed,
                style: texts.titleMedium?.copyWith(
                  color: context.colors.contentAccent,
                ),
              ),
              TextSpan(text: end),
            ],
          ),
        ),
        if (changed.isEmpty)
          Text("Not changed", style: texts.bodySmall?.copyWith(color: quiet)),
      ],
    );
  }
}

extension on String {
  /// This text in what it starts with as [before] did, what is new, and what it
  /// ends with as [before] did, each in whole words.
  (String, String, String) newSince(String before) {
    if (this == before) return (this, "", "");
    final now = _words;
    final then = before._words;
    final most = min(now.length, then.length);
    var start = 0;
    while (start < most && now[start] == then[start]) {
      start++;
    }
    var end = 0;
    while (end < most - start &&
        now[now.length - 1 - end] == then[then.length - 1 - end]) {
      end++;
    }
    return (
      now.take(start).join(),
      now.sublist(start, now.length - end).join(),
      now.skip(now.length - end).join(),
    );
  }

  /// Every word with the space after it.
  List<String> get _words => [
    for (final match in RegExp(r"\S+\s*|\s+").allMatches(this)) match[0]!,
  ];
}

extension _ConflictFactDisplay on skir.EditExpectation {
  /// What it is about.
  String subject(AuthoringDocument document) => switch (this) {
    skir.EditExpectation_valueWrapper(:final value) => value.at.resource.label(
      document,
    ),
    skir.EditExpectation_configurationWrapper(:final value) =>
      value.at.resource.label(document),
    skir.EditExpectation_resourceWrapper(:final value) => value.id.label(
      document,
    ),
    skir.EditExpectation_existsWrapper(:final value) => value.at.resource.label(
      document,
    ),
    skir.EditExpectation_linksWrapper(:final value) => value.resource.label(
      document,
    ),
    skir.EditExpectation_typesWrapper(:final value) => value.resource.label(
      document,
    ),
    _ => "your work",
  };

  /// The part of its subject it is about, or null for all of it.
  String? get part => switch (this) {
    skir.EditExpectation_valueWrapper(:final value) =>
      value.at.path.inWords.nullIfEmpty,
    skir.EditExpectation_configurationWrapper(:final value) => [
      "Kind",
      ?value.at.path.inWords.nullIfEmpty,
    ].join(" of "),
    skir.EditExpectation_existsWrapper(:final value) =>
      value.at.path.inWords.nullIfEmpty,
    skir.EditExpectation_resourceIdsWrapper() => "What exists",
    skir.EditExpectation_linksWrapper() => "Links",
    skir.EditExpectation_typesWrapper() => "Kinds",
    _ => null,
  };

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

import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// What a press leads to, as whoever offers it declared it. The panel decides
/// from these facts how a person says yes.
@immutable
final class ActionConsequence {
  const ActionConsequence(this.recovery, {this.outcome, this.readFirst});

  /// Takes every text from [consequence] with [read].
  ActionConsequence.reading(
    skir.Consequence consequence,
    String Function(skir.ExpressionNode text) read,
  ) : this(
        consequence.recovery,
        outcome: switch (consequence.outcome) {
          final text? => read(text),
          null => null,
        },
        readFirst: switch (consequence.readFirst) {
          final text? => read(text),
          null => null,
        },
      );

  /// One whose texts the Realm already filled in for what is selected.
  ActionConsequence.resolved(skir.Consequence consequence)
    : this.reading(
        consequence,
        (text) => switch (text) {
          skir.ExpressionNode_literalWrapper(:final value) =>
            value.authoredString ?? "",
          _ => "",
        },
      );

  final skir.Recovery recovery;
  final String? outcome;

  /// What a person has to read before they can say yes.
  final String? readFirst;

  HoldWeight get weight => switch (recovery) {
    skir.Recovery.undo => HoldWeight.light,
    skir.Recovery.byHand => HoldWeight.heavy,
    // Whatever this panel does not know could be just as bad.
    _ => HoldWeight.permanent,
  };

  bool get isUndoable => weight == HoldWeight.light;
  bool get isForGood => weight == HoldWeight.permanent;

  /// What happens, and whether it comes back.
  String get told => [
    ?outcome,
    ?switch (weight) {
      HoldWeight.light => "You can undo this.",
      HoldWeight.heavy => null,
      HoldWeight.permanent => "This cannot be undone.",
    },
  ].join(" ");

  /// The hold that says yes.
  ButtonHold hold({String? about, VoidCallback? onStart}) => switch (weight) {
    HoldWeight.light => ButtonHold.light(told, about: about, onStart: onStart),
    HoldWeight.heavy => ButtonHold.heavy(told, about: about, onStart: onStart),
    HoldWeight.permanent => ButtonHold.permanent(
      told,
      about: about,
      onStart: onStart,
    ),
  };

  /// The hold on what a person presses, or null when they have to read first.
  ButtonHold? pressHold({String? about, VoidCallback? onStart}) =>
      readFirst == null ? hold(about: about, onStart: onStart) : null;
}

/// Lets a person read what an action does before they hold to go on.
///
/// Only for what the line beside a button cannot say, or for what began without
/// a button that can be held, such as a drop.
class ConsequenceDialog extends StatelessWidget {
  const ConsequenceDialog({
    required this.label,
    required this.consequence,
    this.about = const [],
    this.destructive = false,
    this.details,
    super.key,
  });

  /// Tells whether the person said yes.
  static Future<bool> ask(
    BuildContext context, {
    required String label,
    required ActionConsequence consequence,
    bool destructive = false,
  }) async =>
      await showAdvancedDialog<bool>(
        context: context,
        builder: (context) => ConsequenceDialog(
          label: label,
          consequence: consequence,
          destructive: destructive,
        ),
      ) ??
      false;

  final String label;
  final ActionConsequence consequence;

  /// The names of what it is about, since the keyboard can be somewhere else
  /// than the selection.
  final List<String> about;

  /// Whether it takes something away, also when that can come back.
  final bool destructive;

  /// What else it touches, for a person to read before they say yes.
  final Widget? details;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(label),
    content: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 480),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: context.spacing.space4,
          children: [
            if (about.isNotEmpty)
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: context.spacing.space1,
                children: [
                  for (final name in about)
                    Text(name, style: Theme.of(context).textTheme.labelLarge),
                ],
              ),
            if (consequence.readFirst case final text?) Text(text),
            ?details,
            if (consequence.told.isNotEmpty) Text(consequence.told),
          ],
        ),
      ),
    ),
    actions: [
      Button(
        label: "Cancel",
        strength: ButtonStrength.plain,
        onPressed: () => Navigator.of(context).pop(false),
      ),
      Button(
        label: label,
        strength: ButtonStrength.solid,
        color: destructive || consequence.isForGood
            ? context.colors.danger
            : null,
        hold: consequence.hold(),
        onPressed: () => Navigator.of(context).pop(true),
      ),
    ],
  );
}

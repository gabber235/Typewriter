import "package:typewriter_panel/typewriter_panel.dart";

/// Stands where something went wrong, with what broke in plain words and
/// [action] to get out of it.
///
/// [details] is what the machine says about it. It helps whoever fixes it and
/// nobody else, so it stands apart and can be copied. A small place shows its
/// first lines instead of the advice.
class ErrorScreen extends StatelessWidget {
  const ErrorScreen({
    this.title = defaultTitle,
    this.text,
    this.details,
    this.behind,
    this.action,
    super.key,
  });

  /// Heading shown when nobody knows more, so one failure always reads the
  /// same.
  static const defaultTitle = "Typewriter hit an error";

  static const _advice =
      "Try again in a moment. If it keeps happening, tell us on Discord.";

  final String title;
  final String? text;
  final String? details;
  final Widget? behind;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final details = this.details?.trim().nullIfEmpty;
    return PlaceBuilder(
      builder: (context, place) {
        final roomy = StandIn.isRoomy(place);
        return StandIn(
          title: title,
          figure: const TypewriterCharacter(doing: TypewriterAct.failed),
          text: text ?? (roomy ? null : details) ?? _advice,
          more: roomy && details != null ? _Details(details) : null,
          behind: behind,
          actions: [
            ?action,
            if (!roomy && details != null) _CopyDetails(details),
          ],
        );
      },
    );
  }
}

class _Details extends StatelessWidget {
  const _Details(this.details);

  final String details;

  @override
  Widget build(BuildContext context) => Well(
    reacts: false,
    child: Padding(
      padding: EdgeInsets.all(context.spacing.space2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Container(
            width: double.infinity,
            padding: EdgeInsets.all(context.spacing.space2),
            constraints: const BoxConstraints(maxHeight: 160),
            child: SingleChildScrollView(
              child: SelectableText(
                details,
                style: Theme.of(context).textTheme.bodySmall!.technical
                    .copyWith(color: context.colors.contentSecondary),
              ),
            ),
          ),
          _CopyDetails(details),
        ],
      ),
    ),
  );
}

class _CopyDetails extends StatelessWidget {
  const _CopyDetails(this.details);

  final String details;

  @override
  Widget build(BuildContext context) => Button(
    label: "Copy details",
    icon: const Icones(MaterialSymbols.content_copy_rounded),
    strength: ButtonStrength.plain,
    size: ButtonSize.small,
    doneLabel: "Copied",
    onPressed: () => Clipboard.setData(ClipboardData(text: details)),
  );
}

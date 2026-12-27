import "package:typewriter_panel/typewriter_panel.dart";

/// Stands where something went wrong, with what broke in plain words and
/// [action] to get out of it.
///
/// [details] is what the machine says about it. Two lines of it show, and all
/// of it can be copied for whoever fixes it.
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
    return StandIn(
      title: title,
      text: text ?? details ?? _advice,
      behind: behind,
      actions: [
        ?action,
        if (details != null)
          Button(
            label: "Copy details",
            icon: const Icones(MaterialSymbols.content_copy_rounded),
            strength: ButtonStrength.plain,
            doneLabel: "Copied",
            onPressed: () => Clipboard.setData(ClipboardData(text: details)),
          ),
      ],
    );
  }
}

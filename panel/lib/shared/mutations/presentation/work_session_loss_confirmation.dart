import "package:typewriter_panel/typewriter_panel.dart";

/// Asks whether protected local work may be discarded with its current scope.
Future<bool> showWorkSessionLossConfirmation(BuildContext context) async =>
    await showAdvancedDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Text("Leave this work session?"),
        content: const Text(
          "Some local work has not reached a safe state. Leaving this account "
          "or organization will discard it.",
        ),
        actions: [
          Button(
            label: "Stay",
            strength: ButtonStrength.plain,
            autofocus: true,
            onPressed: () => Navigator.of(context).pop(false),
          ),
          Button(
            label: "Leave",
            strength: ButtonStrength.solid,
            onPressed: () => Navigator.of(context).pop(true),
          ),
        ],
      ),
    ) ??
    false;

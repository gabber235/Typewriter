import "package:typewriter_panel/typewriter_panel.dart";

/// Shows a dismissible message through the nearest [ScaffoldMessenger].
void showSnackBar(
  BuildContext context, {
  required String message,
  Color? color,
  Color? backgroundColor,
}) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(
        message,
        style: Theme.of(context).textTheme.bodyMedium!.copyWith(color: color),
      ),
      backgroundColor: backgroundColor,
      dismissDirection: DismissDirection.down,
      showCloseIcon: true,
    ),
  );
}

/// Shows [message] using the theme's error colors.
void showErrorSnackBar(BuildContext context, String message) {
  final colorScheme = Theme.of(context).colorScheme;
  showSnackBar(
    context,
    message: message,
    color: colorScheme.onError,
    backgroundColor: colorScheme.error,
  );
}

/// Shows [message] using the panel's success colors.
void showSuccessSnackBar(BuildContext context, String message) {
  showSnackBar(
    context,
    message: message,
    color: context.colors.onSuccess,
    backgroundColor: context.colors.success,
  );
}

/// The snack bars of one place, for an answer that may come after that place
/// is gone.
final class SnackBars {
  SnackBars.of(BuildContext context)
    : _messenger = ScaffoldMessenger.of(context),
      _text = Theme.of(context).textTheme.bodyMedium!,
      _colors = context.colors;

  final ScaffoldMessengerState _messenger;
  final TextStyle _text;
  final TypewriterColors _colors;

  static final _offers = Expando<_UndoOffer>();

  /// Shows that something was done and offers to undo it.
  ///
  /// Only the last thing done is ever offered: it replaces an earlier offer,
  /// shown or waiting, and leaves every other message in the queue. Unlike what
  /// Flutter does with an action, it goes away by itself, because the messages
  /// after it wait for that.
  void showUndoable(String message, {required VoidCallback undo}) {
    if (!_messenger.mounted) return;
    final earlier = _offers[_messenger];
    if (earlier != null && !earlier.shown) {
      earlier
        ..message = message
        ..undo = undo;
      return;
    }
    // An offer that was shown is the message on screen until it closes.
    if (earlier != null) _messenger.hideCurrentSnackBar();
    final offer = _offers[_messenger] = _UndoOffer(message, undo);
    final shown = _messenger.showSnackBar(
      SnackBar(
        content: HookBuilder(
          builder: (context) {
            useEffect(() {
              offer.shown = true;
              return null;
            }, const []);
            return Text(
              offer.message,
              style: _text.copyWith(color: _colors.onSuccess),
            );
          },
        ),
        backgroundColor: _colors.success,
        action: SnackBarAction(
          label: "Undo",
          textColor: _colors.onSuccess,
          onPressed: () => offer.undo(),
        ),
        persist: false,
        dismissDirection: DismissDirection.down,
        showCloseIcon: true,
      ),
    );
    unawaited(
      shown.closed.then((_) {
        if (identical(_offers[_messenger], offer)) _offers[_messenger] = null;
      }),
    );
  }

  void showError(String message) {
    if (!_messenger.mounted) return;
    _messenger.showSnackBar(
      SnackBar(
        content: Text(message, style: _text.copyWith(color: _colors.onDanger)),
        backgroundColor: _colors.danger,
        dismissDirection: DismissDirection.down,
        showCloseIcon: true,
      ),
    );
  }
}

/// What one snack bar offers to undo. It can change until it is [shown].
final class _UndoOffer {
  _UndoOffer(this.message, this.undo);

  String message;
  VoidCallback undo;
  bool shown = false;
}

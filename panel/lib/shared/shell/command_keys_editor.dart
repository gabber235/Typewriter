import "package:typewriter_panel/typewriter_panel.dart";

part "command_keys_editor.freezed.dart";

/// What the user is doing with the keys of one command.
@freezed
sealed class _KeyEdit with _$KeyEdit {
  /// Waits for the key that takes the place of [replaced], or that is added.
  /// [refused] says why the last key could not be used.
  const factory _KeyEdit.listening({KeyChord? replaced, String? refused}) =
      _Listening;

  /// Asks whether other commands may lose the key [pressed]. The answer is for
  /// the keys as they are by then, which another row may have changed.
  const factory _KeyEdit.asking(KeyChord pressed, {KeyChord? replaced}) =
      _Asking;
}

/// Lets the user change, add and remove the keys of [command].
///
/// A key another command has is only taken over after a question. Keys that
/// always stay the same are explained instead.
class CommandKeysEditor extends HookConsumerWidget {
  const CommandKeysEditor(this.command, {super.key});

  final Command command;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final edit = useState<_KeyEdit?>(null);
    final addNode = useFocusNode(debugLabel: "Add a key");
    final bindings = ref.watch(keyBindingsProvider);
    final quiet = Theme.of(context).textTheme.bodySmall
        ?.copyWith(color: context.colors.contentSecondary);

    if (command.keys is! EditableKeys) {
      return Text(switch (command.keys) {
        DirectionKeys(arrowsOnly: false) =>
          "Follows the keys for left, down, up and right.",
        _ => "This key always stays the same.",
      }, style: quiet);
    }

    void stop() {
      edit.value = null;
      // The key that was changed may be gone, but this button always returns.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) addNode.requestFocus();
      });
    }

    void use(KeyBindings next) {
      ref.read(customKeysProvider.notifier).use(next);
      stop();
    }

    Widget listen({KeyChord? replaced, String? refused}) => _KeyListener(
      refused: refused,
      onCancel: stop,
      onLeave: () => edit.value = null,
      onPressed: (pressed) {
        switch (bindings.change(command, pressed, replaced: replaced)) {
          case PossibleKeyChange(:final bindings, losing: []):
            use(bindings);
          case PossibleKeyChange():
            edit.value = _KeyEdit.asking(pressed, replaced: replaced);
          case RefusedKeyChange(:final reason):
            edit.value = _KeyEdit.listening(
              replaced: replaced,
              refused: reason,
            );
        }
      },
    );

    switch (edit.value) {
      case _Listening(:final replaced, :final refused):
        return listen(replaced: replaced, refused: refused);
      case _Asking(:final pressed, :final replaced):
        return switch (bindings.change(command, pressed, replaced: replaced)) {
          final PossibleKeyChange change => _TakeOverQuestion(
            change: change,
            onAccept: () => use(change.bindings),
            onCancel: stop,
          ),
          RefusedKeyChange(:final reason) => listen(
            replaced: replaced,
            refused: reason,
          ),
        };
      case null:
        return Wrap(
          spacing: context.spacing.space2,
          runSpacing: context.spacing.space2,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final chord in bindings.editableChordsOf(command))
              _EditableKey(
                chord,
                onChange: () =>
                    edit.value = _KeyEdit.listening(replaced: chord),
                onRemove: () => use(bindings.without(command, chord)),
              ),
            TextButton.icon(
              focusNode: addNode,
              onPressed: () => edit.value = const _KeyEdit.listening(),
              icon: const Icon(Icons.add_rounded, size: 16),
              label: const Text("Add key"),
            ),
            if (bindings.isCustom(command))
              TextButton.icon(
                onPressed: () => use(bindings.reset(command)),
                icon: const Icon(Icons.restart_alt_rounded, size: 16),
                label: const Text("Reset"),
              ),
          ],
        );
    }
  }
}

/// One key with the buttons to change and remove it.
class _EditableKey extends StatelessWidget {
  const _EditableKey(
    this.chord, {
    required this.onChange,
    required this.onRemove,
  });

  final KeyChord chord;
  final VoidCallback onChange;
  final VoidCallback onRemove;

  static const _height = 36.0;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.06),
      borderRadius: context.shapes.mediumBorderRadius,
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Tooltip(
          message: "Change $chord",
          child: TextButton(
            onPressed: onChange,
            style: TextButton.styleFrom(
              minimumSize: const Size.square(_height),
              padding: EdgeInsets.symmetric(horizontal: context.spacing.space2),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: ShortcutDisplay(shortcut: chord.shown),
          ),
        ),
        IconButton(
          tooltip: "Remove $chord",
          onPressed: onRemove,
          style: IconButton.styleFrom(
            fixedSize: const Size.square(_height),
            minimumSize: Size.zero,
            padding: EdgeInsets.zero,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          icon: const Icon(Icons.close_rounded, size: 14),
        ),
      ],
    ),
  );
}

/// Waits for a key and keeps every other shortcut quiet meanwhile.
///
/// Escape stops it with [onCancel]. Moving the focus elsewhere stops it with
/// [onLeave], which must leave the focus where the user put it.
class _KeyListener extends HookWidget {
  const _KeyListener({
    required this.refused,
    required this.onPressed,
    required this.onCancel,
    required this.onLeave,
  });

  final String? refused;
  final ValueChanged<KeyChord> onPressed;
  final VoidCallback onCancel;
  final VoidCallback onLeave;

  KeyEventResult _onKey(KeyEvent event) {
    if (NavigationCommands.dismiss.read(event) != null) {
      onCancel();
      return KeyEventResult.handled;
    }
    final pressed = KeyChord.pressed(event);
    // Tab leaves, as it does everywhere.
    if (pressed?.isTab ?? false) return KeyEventResult.ignored;
    if (event is KeyDownEvent && pressed != null) onPressed(pressed);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final texts = Theme.of(context).textTheme;
    return Focus(
      focusNode: _useArrivingFocus("Key listener"),
      onKeyEvent: (_, event) => _onKey(event),
      onFocusChange: (focused) {
        if (!focused) onLeave();
      },
      child: Semantics(
        liveRegion: true,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.primaryContainer,
            borderRadius: context.shapes.mediumBorderRadius,
          ),
          child: Padding(
            padding: EdgeInsets.all(context.spacing.space3),
            child: DefaultTextStyle.merge(
              style: TextStyle(
                color: Theme.of(context).colorScheme.onPrimaryContainer,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: context.spacing.space1,
                children: [
                  if (refused case final refused?) Text(refused),
                  Text(
                    refused == null ? "Press the new key" : "Press another key",
                    style: texts.labelLarge?.copyWith(
                      color: Theme.of(context).colorScheme.onPrimaryContainer,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Says who has the key now and what they keep, before it is taken over.
class _TakeOverQuestion extends HookWidget {
  const _TakeOverQuestion({
    required this.change,
    required this.onAccept,
    required this.onCancel,
  });

  final PossibleKeyChange change;
  final VoidCallback onAccept;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) => ManagedActionSet(
    shortcuts: [
      ActionShortcut(
        command: NavigationCommands.dismiss,
        priority: 100,
        onInvoke: (_) => onCancel(),
        show: false,
      ),
    ],
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: context.spacing.space2,
      children: [
        for (final command in change.losing)
          Semantics(
            liveRegion: true,
            child: _Loss(command, change.bindings.hintsOf(command)),
          ),
        Wrap(
          spacing: context.spacing.space2,
          runSpacing: context.spacing.space2,
          children: [
            FilledButton(
              focusNode: _useArrivingFocus("Use it here"),
              onPressed: onAccept,
              child: const Text("Use it here"),
            ),
            TextButton(onPressed: onCancel, child: const Text("Cancel")),
          ],
        ),
      ],
    ),
  );
}

class _Loss extends StatelessWidget {
  const _Loss(this.command, this.kept);

  final Command command;
  final List<ShortcutActivator> kept;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: context.spacing.space2,
    runSpacing: context.spacing.space1,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      Text(
        kept.isEmpty
            ? "${command.label} uses this key now. It will have no key left."
            : "${command.label} uses this key now. It keeps",
      ),
      for (final hint in kept) ShortcutDisplay(shortcut: hint),
    ],
  );
}

/// A focus node that takes the focus as soon as it is on screen, also from the
/// button that made way for it, and scrolls to where the user has to look.
FocusNode _useArrivingFocus(String debugLabel) {
  final node = useFocusNode(debugLabel: debugLabel);
  useEffect(() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final context = node.context;
      if (context == null || !context.mounted) return;
      node.requestFocus();
      unawaited(
        Scrollable.ensureVisible(
          context,
          alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        ),
      );
    });
    return null;
  }, [node]);
  return node;
}

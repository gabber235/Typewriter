import "package:typewriter_panel/typewriter_panel.dart";

part "command_row.freezed.dart";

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

/// One command: what it is called, what it does and its keys.
///
/// The keys are where they are changed. Pressing one makes it wait for another,
/// and the cross on it takes it away. Whatever has to be said about that takes
/// the place of the description, so the row stays where it is. A key another
/// command has is only taken over after a question.
///
/// The keyboard moves over the row as one, and goes into it for the keys.
class CommandRow extends HookConsumerWidget {
  const CommandRow(this.command, {super.key});

  final Command command;

  /// The narrowest row that fits the keys beside the name.
  static const _keysBeside = 420.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final edit = useState<_KeyEdit?>(null);
    final addNode = useFocusNode(debugLabel: "Add shortcut");
    final bindings = ref.watch(keyBindingsProvider);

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

    void press(KeyChord pressed, KeyChord? replaced) {
      switch (bindings.change(command, pressed, replaced: replaced)) {
        case PossibleKeyChange(:final bindings, losing: []):
          use(bindings);
        case PossibleKeyChange():
          edit.value = _KeyEdit.asking(pressed, replaced: replaced);
        case RefusedKeyChange(:final reason):
          edit.value = _KeyEdit.listening(replaced: replaced, refused: reason);
      }
    }

    final editing = edit.value;
    final question = switch (editing) {
      _Asking(:final pressed, :final replaced) => switch (bindings.change(
        command,
        pressed,
        replaced: replaced,
      )) {
        final PossibleKeyChange change => (pressed: pressed, change: change),
        RefusedKeyChange() => null,
      },
      _ => null,
    };
    final keys = question != null
        ? _Answer(
            pressed: question.pressed,
            onAccept: () => use(question.change.bindings),
            onCancel: stop,
          )
        : command.keys is! EditableKeys
        ? Tooltip(
            message: switch (command.keys) {
              DirectionKeys(arrowsOnly: false) =>
                "Change these keys under Direction keys in Getting around.",
              _ => "You can’t change this shortcut.",
            },
            child: Padding(
              // In line with the keys that can be pressed.
              padding:
                  const EdgeInsets.symmetric(vertical: _ChangeableKey._out) +
                  _KeyFace.room(context),
              child: CommandKeysList(command),
            ),
          )
        : _Keys(
            command: command,
            bindings: bindings,
            listening: editing is _Listening,
            replaced: editing is _Listening ? editing.replaced : null,
            addNode: addNode,
            onListen: (replaced) =>
                edit.value = _KeyEdit.listening(replaced: replaced),
            onPressed: (pressed) =>
                press(pressed, editing is _Listening ? editing.replaced : null),
            onUse: use,
            onStop: stop,
            onLeave: () => edit.value = null,
          );
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          command.label,
          style: context.theme.textTheme.labelLarge?.copyWith(
            color: context.colors.contentPrimary,
          ),
        ),
        ElasticMessageSwitcher(
          child: question != null
              ? _Losses(question.change, key: const ValueKey("question"))
              : editing is _Listening && editing.refused != null
              ? _Note(
                  editing.refused!,
                  key: ValueKey(editing.refused),
                  color: context.colors.contentDanger,
                )
              : _Note(command.description, key: const ValueKey("description")),
        ),
      ],
    );
    // Around the area, since standing on the row also shows what it offers.
    return RevealScope(
      child: FocusArea(
        enabled: command.keys is EditableKeys,
        radius: context.shapes.medium,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: context.spacing.space3,
            vertical: context.spacing.space1,
          ),
          child: LayoutBuilder(
            builder: (context, constraints) =>
                constraints.maxWidth < _keysBeside
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: context.spacing.space2,
                    children: [words, keys],
                  )
                : Row(
                    spacing: context.spacing.space4,
                    children: [
                      Expanded(child: words),
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: constraints.maxWidth * 0.6,
                        ),
                        child: keys,
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

/// A line below the name.
class _Note extends StatelessWidget {
  const _Note(this.text, {this.color, super.key});

  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: color != null,
    child: Text(
      text,
      style: context.theme.textTheme.bodySmall?.copyWith(
        color: color ?? context.colors.contentSecondary,
      ),
    ),
  );
}

/// The keys a person can change, with the one that waits for another.
class _Keys extends StatelessWidget {
  const _Keys({
    required this.command,
    required this.bindings,
    required this.listening,
    required this.replaced,
    required this.addNode,
    required this.onListen,
    required this.onPressed,
    required this.onUse,
    required this.onStop,
    required this.onLeave,
  });

  final Command command;
  final KeyBindings bindings;
  final bool listening;
  final KeyChord? replaced;
  final FocusNode addNode;
  final ValueChanged<KeyChord?> onListen;
  final ValueChanged<KeyChord> onPressed;
  final ValueChanged<KeyBindings> onUse;
  final VoidCallback onStop;
  final VoidCallback onLeave;

  @override
  Widget build(BuildContext context) {
    final chords = bindings.editableChordsOf(command);
    final always = bindings.chordsOf(command).skip(chords.length);
    void remove(KeyChord chord) => onUse(bindings.without(command, chord));
    final listener = _KeyListener(
      key: const ValueKey("listener"),
      onPressed: onPressed,
      onCancel: onStop,
      onLeave: onLeave,
    );
    return TapRegion(
      onTapOutside: listening ? (_) => onLeave() : null,
      child: Wrap(
        alignment: WrapAlignment.end,
        crossAxisAlignment: WrapCrossAlignment.center,
        runSpacing: context.spacing.space1,
        children: [
          if (bindings.isCustom(command) && !listening)
            Revealed(
              child: Button.icon(
                label: "Restore default shortcuts",
                icon: const Icon(Icons.restart_alt_rounded),
                size: ButtonSize.small,
                onPressed: () => onUse(bindings.reset(command)),
              ),
            ),
          if (!listening)
            if (chords.isEmpty && always.isEmpty)
              Button(
                label: "Add shortcut",
                icon: const Icon(Icons.add_rounded),
                strength: ButtonStrength.plain,
                size: ButtonSize.small,
                focusNode: addNode,
                onPressed: () => onListen(null),
              )
            else
              Padding(
                // What changes the keys stands apart from the keys.
                padding: EdgeInsets.only(right: context.spacing.space2),
                child: Revealed(
                  child: Button.icon(
                    label: "Add shortcut",
                    icon: const Icon(Icons.add_rounded),
                    size: ButtonSize.small,
                    focusNode: addNode,
                    onPressed: () => onListen(null),
                  ),
                ),
              ),
          for (final chord in chords)
            if (listening && chord == replaced) ...[
              Button(
                label: "Remove",
                tooltip: "Remove $chord from this action",
                icon: const Icon(Icons.delete_outline_rounded),
                size: ButtonSize.small,
                strength: ButtonStrength.plain,
                color: context.colors.danger,
                onPressed: () => remove(chord),
              ),
              listener,
            ] else
              _ChangeableKey(
                chord,
                onChange: () => onListen(chord),
                onRemove: () => remove(chord),
              ),
          for (final chord in always)
            Tooltip(
              message: "You can’t change this shortcut.",
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: _ChangeableKey._out,
                ),
                child: _KeyFace(chord),
              ),
            ),
          if (listening && !chords.contains(replaced)) listener,
        ],
      ),
    );
  }
}

/// A key that listens for another once it is pressed. A small cross on its
/// corner takes it away, and so does the key for deleting. A finger presses the
/// key and finds the same there.
class _ChangeableKey extends HookWidget {
  const _ChangeableKey(
    this.chord, {
    required this.onChange,
    required this.onRemove,
  });

  final KeyChord chord;
  final VoidCallback onChange;
  final VoidCallback onRemove;

  static const _cross = 16.0;

  /// How far the cross stands out, which puts its middle on the corner.
  static const _out = 6.0;

  @override
  Widget build(BuildContext context) {
    final mouse = RendererBinding.instance.mouseTracker;
    useListenable(mouse);
    return ManagedActionSet(
      shortcuts: [
        ActionShortcut(
          command: ItemCommands.delete,
          label: "Remove",
          priority: 100,
          onInvoke: (_) => onRemove(),
        ),
      ],
      child: RevealScope(
        child: Stack(
          children: [
            Padding(
              // Room for the cross, which would not hear a pointer outside.
              padding: const EdgeInsets.symmetric(vertical: _out),
              child: Pressable(
                tooltip: "Replace $chord",
                radius: context.shapes.medium,
                onPressed: onChange,
                child: _KeyFace(chord),
              ),
            ),
            if (mouse.mouseIsConnected)
              Positioned(
                top: 0,
                right: 0,
                child: Revealed(
                  child: ExcludeFocus(
                    child: Pressable(
                      tooltip: "Remove $chord from this action",
                      fill: context.colors.danger,
                      color: context.colors.danger.readableOn(
                        context.colors.danger,
                        contrast: 4.8,
                      ),
                      radius: _cross / 2,
                      onPressed: onRemove,
                      child: const SizedBox.square(
                        dimension: _cross,
                        child: Icon(Icons.close_rounded, size: 11),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _KeyFace extends StatelessWidget {
  const _KeyFace(this.chord);

  final KeyChord chord;

  @override
  Widget build(BuildContext context) => Padding(
    padding: room(context),
    child: ShortcutDisplay(shortcut: chord.shown),
  );

  /// What lies around a key, as much below its lower edge as above it.
  static EdgeInsets room(BuildContext context) =>
      EdgeInsets.fromLTRB(5, 6, 5, 6 + ShortcutDisplay.edgeOf(context));
}

/// Waits for a key and keeps every other shortcut quiet meanwhile.
///
/// Escape stops it with [onCancel]. Moving the focus elsewhere stops it with
/// [onLeave], which must leave the focus where the user put it.
class _KeyListener extends HookWidget {
  const _KeyListener({
    required this.onPressed,
    required this.onCancel,
    required this.onLeave,
    super.key,
  });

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
  Widget build(BuildContext context) => Focus(
    focusNode: _useArrivingFocus("Key listener"),
    onKeyEvent: (_, event) => _onKey(event),
    onFocusChange: (focused) {
      if (!focused) onLeave();
    },
    child: Semantics(
      liveRegion: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: context.colors.contentBrand.withValues(alpha: 0.16),
          borderRadius: context.shapes.mediumBorderRadius,
        ),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: context.spacing.space3,
            vertical: context.spacing.space1,
          ),
          child: ButtonLabel(
            text: "Press your shortcut",
            rippling: true,
            style: context.theme.textTheme.labelLarge!.copyWith(
              color: context.colors.contentBrand,
            ),
          ),
        ),
      ),
    ),
  );
}

/// The key that was pressed, and whether it may be used here.
class _Answer extends HookWidget {
  const _Answer({
    required this.pressed,
    required this.onAccept,
    required this.onCancel,
  });

  final KeyChord pressed;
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
    child: Wrap(
      alignment: WrapAlignment.end,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: context.spacing.space2,
      runSpacing: context.spacing.space1,
      children: [
        _KeyFace(pressed),
        Button(
          label: "Cancel",
          strength: ButtonStrength.plain,
          size: ButtonSize.small,
          onPressed: onCancel,
        ),
        Button(
          label: "Move shortcut here",
          strength: ButtonStrength.solid,
          size: ButtonSize.small,
          focusNode: _useArrivingFocus("Move shortcut here"),
          onPressed: onAccept,
        ),
      ],
    ),
  );
}

/// Who has the key now, and what they keep.
class _Losses extends StatelessWidget {
  const _Losses(this.change, {super.key});

  final PossibleKeyChange change;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: DefaultTextStyle.merge(
      style: context.theme.textTheme.bodySmall?.copyWith(
        color: context.colors.contentWarning,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: context.spacing.space1,
        children: [
          for (final command in change.losing)
            if (change.bindings.hintsOf(command) case final kept)
              Wrap(
                spacing: context.spacing.space2,
                runSpacing: context.spacing.space1,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    kept.isEmpty
                        ? "“${command.label}” will have no shortcut left."
                        : "“${command.label}” will still work with",
                  ),
                  for (final hint in kept)
                    ShortcutDisplay(shortcut: hint, size: 10),
                ],
              ),
        ],
      ),
    ),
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

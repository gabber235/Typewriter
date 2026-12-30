import "package:typewriter_panel/typewriter_panel.dart";

part "action_shortcuts.freezed.dart";
part "action_shortcuts.g.dart";

/// Callback invoked by an action with the caller's Riverpod [WidgetRef].
typedef ActionInvoke = FutureOr<void> Function(WidgetRef ref);

/// Callback invoked by an action whose keys each mean a direction.
typedef DirectionInvoke = FutureOr<void> Function(
  WidgetRef ref,
  TraversalDirection direction,
);

/// Callback invoked by an action whose keys are the digits. The first digit
/// gives zero.
typedef NumberInvoke = FutureOr<void> Function(WidgetRef ref, int index);

/// What a [Command] does here, and optionally how the action row shows it.
///
/// The [command] owns the keys, the name and the description, so a widget
/// cannot bind a key the shortcut overview does not know. Give a [label] only
/// where a more exact word helps, such as "Revoke join code" for deleting.
/// Within one registry the greater [priority] wins when mounted sets offer the
/// same command, and it orders the actions of one set. How close an action is
/// to the user comes from [Command.reach] and from where its set stands, so a
/// priority never has to outbid other widgets. Keyboard dispatch follows
/// Flutter's nearest shortcut scope.
@Freezed(copyWith: true)
sealed class ActionShortcut with _$ActionShortcut {
  const factory ActionShortcut({
    required Command command,
    required int priority,
    String? label,
    String? description,
    Widget? icon,
    ActionInvoke? onInvoke,

    /// Asks a person to hold the keys, like a button that has to be held. The action row shows
    /// how far they are and what it is about.
    ButtonHold? hold,

    /// Whether it takes something away, which turns the hold red.
    @Default(false) bool destructive,
    @Default(true) bool show,
    GlobalKey? owner,
  }) = PlainActionShortcut;

  /// Answers a command with [DirectionKeys].
  const factory ActionShortcut.direction({
    required Command command,
    required int priority,
    required DirectionInvoke onDirection,
    String? label,
    String? description,
    Widget? icon,
    @Default(true) bool show,
    GlobalKey? owner,
  }) = DirectionActionShortcut;

  /// Answers a command with [NumberKeys]. Digits from [count] on do nothing.
  const factory ActionShortcut.number({
    required Command command,
    required int priority,
    required NumberInvoke onNumber,
    required int count,
    String? label,
    String? description,
    Widget? icon,
    @Default(true) bool show,
    GlobalKey? owner,
  }) = NumberActionShortcut;

  const ActionShortcut._();

  String get shownLabel => label ?? command.label;

  /// The command's own description would say too much beside a more exact
  /// [label], so that label stands in for it.
  String get shownDescription => description ?? label ?? command.description;

  /// What pressing the action itself, instead of its key, runs. Null when it
  /// needs a key to know the direction or the number.
  ActionInvoke? get pressInvoke => switch (this) {
    PlainActionShortcut(:final onInvoke) => onInvoke,
    DirectionActionShortcut() || NumberActionShortcut() => null,
  };

  /// What a person has to hold the action for, or null when a press is enough.
  ButtonHold? get heldFor => switch (this) {
    PlainActionShortcut(:final hold) => hold,
    DirectionActionShortcut() || NumberActionShortcut() => null,
  };

  bool get isDestructive => switch (this) {
    PlainActionShortcut(:final destructive) => destructive,
    DirectionActionShortcut() || NumberActionShortcut() => false,
  };

  /// What pressing [bound] runs, or null when nothing answers it.
  ActionInvoke? _invokeFor(BoundChord bound) => switch (this) {
    PlainActionShortcut(:final onInvoke) => onInvoke,
    DirectionActionShortcut(:final onDirection) => switch (bound.argument) {
      final TraversalDirection direction => (ref) => onDirection(
        ref,
        direction,
      ),
      _ => null,
    },
    NumberActionShortcut(:final onNumber, :final count) =>
      switch (bound.argument) {
        final int index when index < count => (ref) => onNumber(ref, index),
        _ => null,
      },
  };
}

/// Orders actions from the furthest to the closest to what the user is doing.
///
/// First by [Command.reach], then by how deep the set that offers the action
/// stands: only sets around the focus take part, so the deepest is the nearest
/// to it. Actions of one set follow their priority.
int compareCloseness(ActionShortcut a, ActionShortcut b) {
  int depth(ActionShortcut action) =>
      (action.owner?.currentContext as Element?)?.depth ?? 0;
  final reach = a.command.reach.index.compareTo(b.command.reach.index);
  if (reach != 0) return reach;
  // Nothing that works everywhere is nearer than the rest of it.
  final distance = a.command.reach == CommandReach.everywhere
      ? 0
      : depth(a).compareTo(depth(b));
  return distance != 0 ? distance : a.priority.compareTo(b.priority);
}

/// Riverpod registry of mounted action sets and their winning actions.
///
/// Each action set owns its registration through a [GlobalKey]. Re registering
/// replaces that set's previous entries, while [sweep] removes entries whose
/// owner is no longer mounted. The registry supplies the visible `ActionRow`;
/// keyboard handlers are installed separately by [RegisteredActionShortcuts].
@riverpod
class ActionShortcuts extends _$ActionShortcuts {
  @override
  Map<Command, ActionShortcut> build() => {};

  /// Replaces the entries owned by [key] and merges the supplied actions.
  ///
  /// When commands collide, the action with the greater [ActionShortcut.priority]
  /// remains registered. Equal priorities favor the new registration.
  void register(GlobalKey key, List<ActionShortcut> shortcuts) {
    final updated = Map<Command, ActionShortcut>.from(state)
      // We know every shortcut that was managed by this global key is now invalid.
      ..removeWhere((id, shortcut) => shortcut.owner == key);

    if (shortcuts.isEmpty) {
      state = updated;
      return;
    }

    for (final shortcut in shortcuts) {
      final withOwner = shortcut.copyWith(owner: key);
      final current = updated[withOwner.command];
      if (current == null || withOwner.priority >= current.priority) {
        updated[withOwner.command] = withOwner;
      }
    }

    state = updated;
  }

  /// Retires an owner after unmount, including when its provider scope closes.
  void unregister(GlobalKey key) {
    if (ref.mounted) register(key, const []);
  }

  /// Removes registered actions whose owning widget has unmounted.
  void sweep() {
    if (state.isEmpty) return;
    final updated = Map<Command, ActionShortcut>.from(state)
      ..removeWhere(
        (id, shortcut) =>
            shortcut.owner != null && shortcut.owner!.currentContext == null,
      );
    state = updated;
  }

  @override
  bool updateShouldNotify(
    Map<Command, ActionShortcut> previous,
    Map<Command, ActionShortcut> next,
  ) {
    return !mapEquals(previous, next);
  }
}

/// Keeps the global action registry free of unmounted owners.
///
/// Place this above action sets. It watches the registry and schedules a sweep
/// after each relevant frame, avoiding provider mutation during widget build.
class GlobalActionsManager extends HookConsumerWidget {
  const GlobalActionsManager({required this.child, super.key});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(actionShortcutsProvider);
    useEffect(() {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted) return;
        ref.read(actionShortcutsProvider.notifier).sweep();
      });
      return null;
    });
    return child;
  }
}

/// Enables actions only while this subtree owns focus.
///
/// This is the usual wrapper for feature actions. Focused sets register
/// keyboard actions and appear in `ActionRow`; unfocused sets contribute
/// neither, preventing inactive surfaces from handling the same key.
class ManagedActionSet extends HookConsumerWidget {
  const ManagedActionSet({required this.shortcuts, this.child, super.key});
  final List<ActionShortcut> shortcuts;
  final Widget? child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasFocus = useState(false);
    return RegisteredActionShortcuts(
      shortcuts: hasFocus.value ? shortcuts : [],
      child: Focus(
        canRequestFocus: false,
        onFocusChange: (focus) => hasFocus.value = focus,
        child: ActionSet(
          shortcuts: hasFocus.value ? shortcuts : [],
          child: child,
        ),
      ),
    );
  }
}

/// Answers [shortcuts] wherever the keyboard is on the page, before what has it
/// does, for something that stays open until a person closes it.
///
/// It leaves the keys alone while a person types or is in another mode, and
/// while a menu, a dialog or another page lies over this one. A key that also
/// presses what has the keyboard, such as Space on a button, does that. Only an
/// item of the page, such as a card, gives it up.
class AnswersAnywhere extends HookConsumerWidget {
  const AnswersAnywhere({
    required this.shortcuts,
    required this.child,
    super.key,
  });

  final List<ActionShortcut> shortcuts;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final latest = useRef(shortcuts)..value = shortcuts;
    useEffect(() {
      KeyEventResult answer(KeyEvent event) {
        if (event is KeyUpEvent || !context.mounted || _covered(context)) {
          return KeyEventResult.ignored;
        }
        if (ref.read(activeCommandModeProvider) != CommandMode.normal) {
          return KeyEventResult.ignored;
        }
        final bindings = ref.read(keyBindingsProvider);
        if (bindings.read(ItemCommands.activate, event) != null && _pressable) {
          return KeyEventResult.ignored;
        }
        for (final action in latest.value) {
          final bound = bindings.read(action.command, event);
          final invoke = bound == null ? null : action._invokeFor(bound);
          if (invoke == null) continue;
          if (event is KeyDownEvent || action.command.repeats) {
            if (invoke(ref) case final Future<void> running) {
              unawaited(running);
            }
          }
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      }

      FocusManager.instance.addEarlyKeyEventHandler(answer);
      return () => FocusManager.instance.removeEarlyKeyEventHandler(answer);
    }, const []);
    return ActionSet(shortcuts: shortcuts, child: child);
  }

  /// Whether the keyboard is on something that it can press.
  static bool get _pressable {
    final focused = FocusManager.instance.primaryFocus?.context;
    if (focused == null || SelectableScope.focusIsOnItem) return false;
    return Actions.maybeFind<ActivateIntent>(focused) != null;
  }

  static bool _covered(BuildContext context) {
    final focused = FocusManager.instance.primaryFocus?.context;
    return PopupFocusHold.routesHolding(context)
            .any((route) => !route.isCurrent) ||
        focused?.findAncestorWidgetOfExactType<PopupFocusHold>() != null;
  }
}

/// Installs [shortcuts] with the keys their commands have right now.
///
/// A [ModeCommand] gets its keys only while its mode is on. When two of the
/// [shortcuts] answer the same key, the greater priority wins.
class RegisteredActionShortcuts extends HookConsumerWidget {
  const RegisteredActionShortcuts({
    required this.shortcuts,
    required this.child,
    super.key,
  });
  final List<ActionShortcut> shortcuts;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final regKey = useGlobalKey(debugLabel: "ShortcutActionSet");
    final bindings = ref.watch(keyBindingsProvider);
    final mode = ref.watch(activeCommandModeProvider);
    final holds = _useKeyHolds(ref, shortcuts);
    final keys = <ShortcutActivator, Intent>{};
    final actions = <Type, Action<Intent>>{
      _ActionIntent: CallbackAction<_ActionIntent>(
        onInvoke: (intent) => intent.invoke(ref),
      ),
    };

    // Flutter runs the first activator that matches, so the greater priority
    // goes first where two actions answer the same key.
    final byPriority = [...shortcuts];
    mergeSort(byPriority, compare: (a, b) => b.priority.compareTo(a.priority));
    for (final action in byPriority) {
      final command = action.command;
      assert(
        allCommands.contains(command),
        "${command.id} is missing from commandGroups.",
      );
      assert(
        action is! NumberActionShortcut ||
            action.count <= (command.keys as NumberKeys).count,
        "${command.id} has fewer digits than choices.",
      );
      if (command case ModeCommand(mode: final own) when own != mode) continue;
      for (final bound in bindings.boundChordsOf(command)) {
        final invoke = action.heldFor == null
            ? action._invokeFor(bound)
            : (_) => holds.press(action);
        if (invoke == null) continue;
        // The letter belongs to the text for as long as somebody types.
        if (mode == CommandMode.typing &&
            command.keys is EditableKeys &&
            !command.helpsTyping &&
            bound.chord.writesText) {
          continue;
        }
        final intent = command.intent;
        if (intent != null) {
          actions.putIfAbsent(
            intent.type,
            () => intent.action(() => invoke(ref)),
          );
        }
        for (final activator in bound.chord.listeners(
          repeats: command.repeats,
        )) {
          keys[activator] = intent?.intent ?? _ActionIntent(invoke);
        }
      }
    }

    assert(_placesOverlap(context), "Checks CommandPlace.overlaps.");
    return Shortcuts(
      key: regKey,
      shortcuts: keys,
      child: Actions(
        actions: actions,
        child: kDebugMode
            ? _CommandsAbove({
                ...?_CommandsAbove.of(context),
                for (final action in shortcuts) action.command,
              }, child: child)
            : child,
      ),
    );
  }

  /// Fails when two commands answer at the same moment although their places
  /// say they never do. The user could then give both the same key.
  bool _placesOverlap(BuildContext context) {
    final here = [for (final action in shortcuts) action.command];
    for (final command in here) {
      for (final other in [...?_CommandsAbove.of(context), ...here]) {
        assert(
          command == other || !command.placeExcludes(other),
          "${command.id} and ${other.id} work at the same moment. Let "
          "CommandPlace.overlaps say so.",
        );
      }
    }
    return true;
  }
}

_KeyHolds _useKeyHolds(WidgetRef ref, List<ActionShortcut> shortcuts) {
  final vsync = useSingleTickerProvider();
  final holds = useMemoized(
    () => _KeyHolds(vsync, ref, ref.read(heldActionProvider.notifier)),
    [vsync],
  );
  useEffect(() => holds.dispose, [holds]);
  return holds..follow(shortcuts);
}

/// Runs an action only once its keys were held long enough.
final class _KeyHolds {
  _KeyHolds(this._vsync, this._ref, this._row);

  final TickerProvider _vsync;
  final WidgetRef _ref;
  final HeldAction _row;

  /// Only a set with an action to hold needs one.
  HoldClock? _clock;
  ActionShortcut? _action;

  void press(ActionShortcut action) {
    final clock = _clock ??= HoldClock(_vsync)
      ..onHeld = _held
      ..onLetGo = _letGo;
    if (clock.heldByKeys) return;
    clock.hold = action.heldFor;
    _action = action;
    _row.begin(action, clock);
    if (!clock.gripKeys()) _row.slipped(clock);
  }

  void _held() {
    final action = _action;
    _action = null;
    _row.end(_clock!);
    if (action?.pressInvoke?.call(_ref) case final Future<void> running) {
      unawaited(running);
    }
  }

  void _letGo() {
    final clock = _clock!;
    if (!clock.gripped) return;
    clock.letGo();
    _row.slipped(clock);
  }

  /// The [shortcuts] can change while a person holds one of them. They said yes
  /// to what they read, so anything else ends the hold.
  void follow(List<ActionShortcut> shortcuts) {
    final clock = _clock;
    final action = _action;
    if (clock == null || action == null || !clock.gripped) return;
    final now = shortcuts.firstWhereOrNull(
      (shortcut) => shortcut.command == action.command,
    );
    final hold = now?.heldFor;
    if (hold != null && hold.question == clock.hold?.question) {
      _action = now;
      return;
    }
    _action = null;
    clock.letGo();
    WidgetsBinding.instance.addPostFrameCallback((_) => _row.end(clock));
  }

  void dispose() {
    final clock = _clock;
    if (clock == null) return;
    // Providers may not change while widgets go away.
    scheduleMicrotask(() => _row.end(clock));
    clock.dispose();
  }
}

/// The commands that answer around this widget.
class _CommandsAbove extends InheritedWidget {
  const _CommandsAbove(this.commands, {required super.child});

  final Set<Command> commands;

  /// Reads without following: these commands only serve a debug check, which
  /// runs again whenever the commands inside change.
  static Set<Command>? of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_CommandsAbove>()?.commands;

  @override
  bool updateShouldNotify(_CommandsAbove oldWidget) => false;
}

class _ActionIntent extends Intent {
  const _ActionIntent(this.invoke);
  final ActionInvoke invoke;
}

/// Publishes [shortcuts] in the visible action registry independently of focus.
///
/// Use this for actions that belong to an always active surface. Use
/// [ManagedActionSet] when registration must follow subtree focus. This widget
/// does not install keyboard handlers; [RegisteredActionShortcuts] owns those.
class ActionSet extends HookConsumerWidget {
  const ActionSet({required this.shortcuts, this.child, super.key});
  final List<ActionShortcut> shortcuts;
  final Widget? child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final regKey = useGlobalKey(debugLabel: "ActionSet");
    final registry = ref.read(actionShortcutsProvider.notifier);
    useEffect(
      () => () {
        scheduleMicrotask(() {
          registry.unregister(regKey);
        });
      },
      [registry, regKey],
    );
    useDelayedExecution(() {
      if (!context.mounted) return;
      ref.read(actionShortcutsProvider.notifier).register(regKey, shortcuts);
    }, [regKey, shortcuts]);
    return KeyedSubtree(key: regKey, child: child ?? const SizedBox.shrink());
  }
}

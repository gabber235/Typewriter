import "package:typewriter_panel/typewriter_panel.dart";

/// Teaches the shortcuts that fit what the user is doing right now.
///
/// The action closest to the user stands at the far right, see
/// [compareCloseness]. What works everywhere stands quietly at the left, since
/// it never changes. A narrow row leaves out the furthest actions first, except
/// the one that opens the overview of all of them. On a phone the row is empty.
///
/// An action whose keys somebody holds always shows, wherever the row would
/// leave it out: this is where they see how far they are.
class ActionRow extends ConsumerWidget {
  const ActionRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final registered = ref.watch(actionShortcutsProvider);
    final mode = ref.watch(activeCommandModeProvider);
    final held = ref.watch(heldActionProvider);

    bool works(ActionShortcut action) => switch (action.command) {
      ModeCommand(mode: final own) => own == mode,
      _ => true,
    };
    bool isHeld(ActionShortcut action) =>
        action.command == held?.action.command;
    final actions = [
      if (!context.isMobile)
        for (final action in registered.values)
          if (action.show &&
              works(action) &&
              !isHeld(action) &&
              (action.owner == null || action.owner!.currentContext != null))
            action,
      ?held?.action,
    ];
    if (actions.isEmpty) return const SizedBox.shrink();
    mergeSort(actions, compare: compareCloseness);
    final everywhere = actions
        .where((action) => action.command.reach == CommandReach.everywhere)
        .length;

    return _StepsBack(
      needed: held != null,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          context.spacing.space4,
          context.spacing.space1,
          context.spacing.space4,
          context.spacing.space2,
        ),
        child: _ActionRowLayout(
          leading: everywhere,
          kept: {
            for (final (index, action) in actions.indexed)
              if (isHeld(action) ||
                  action.command == GeneralCommands.showShortcuts)
                index,
          },
          children: [
            for (final (index, action) in actions.indexed)
              if (index < everywhere)
                _ActionShortcutButton(
                  key: ValueKey(action.command),
                  action: action,
                  quiet: true,
                )
              else
                _Arrival(
                  key: ValueKey(action.command),
                  child: _ActionShortcutButton(
                    action: action,
                    held: isHeld(action) ? held : null,
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

/// Keeps the row in the background of the work, until the pointer comes to it
/// or it is [needed] to show how far a held action is.
class _StepsBack extends HookWidget {
  const _StepsBack({required this.needed, required this.child});

  static const _back = 0.6;

  final bool needed;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final near = useState(false);
    final full = near.value || needed || MediaQuery.highContrastOf(context);
    return MouseRegion(
      hitTestBehavior: HitTestBehavior.translucent,
      onEnter: (_) => near.value = true,
      onExit: (_) => near.value = false,
      child: AnimatedOpacity(
        opacity: full ? 1 : _back,
        duration: context.motion(full ? 140.ms : 320.ms),
        curve: Curves.easeOutCubic,
        child: child,
      ),
    );
  }
}

/// Fades in an action that just became possible, which is the moment to learn
/// its key.
class _Arrival extends StatelessWidget {
  const _Arrival({required this.child, super.key});

  static const _rise = 8.0;

  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: context.motion(320.ms),
    curve: Curves.easeOutCubic,
    builder: (context, shown, child) => Opacity(
      opacity: shown,
      child: Transform.translate(
        offset: Offset(0, _rise * (1 - shown)),
        child: child,
      ),
    ),
    child: child,
  );
}

class _ActionRowParentData extends ContainerBoxParentData<RenderBox> {
  bool isVisible = false;
}

/// Puts the first [leading] children at the left and the others at the right.
///
/// The last child matters most: what does not fit is left out from the first
/// child on. The children at [kept] always stay.
class _ActionRowLayout extends MultiChildRenderObjectWidget {
  const _ActionRowLayout({
    required this.leading,
    required this.kept,
    super.children,
  });

  final int leading;
  final Set<int> kept;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderActionRowLayout(leading: leading, kept: kept);

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _RenderActionRowLayout renderObject,
  ) {
    renderObject
      ..leading = leading
      ..kept = kept;
  }
}

class _RenderActionRowLayout extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _ActionRowParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _ActionRowParentData> {
  _RenderActionRowLayout({required this._leading, required this._kept});

  int _leading;
  int get leading => _leading;
  set leading(int value) {
    if (_leading == value) return;
    _leading = value;
    markNeedsLayout();
  }

  Set<int> _kept;
  Set<int> get kept => _kept;
  set kept(Set<int> value) {
    if (setEquals(_kept, value)) return;
    _kept = value;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderObject child) {
    if (child.parentData is! _ActionRowParentData) {
      child.parentData = _ActionRowParentData();
    }
  }

  @override
  void performLayout() {
    final childConstraints = BoxConstraints();

    final childSizes = <RenderBox, Size>{};
    final children = <RenderBox>[];
    var child = firstChild;
    while (child != null) {
      child.layout(childConstraints, parentUsesSize: true);
      childSizes[child] = child.size;
      children.add(child);
      child = childAfter(child);
    }

    final maxWidth = constraints.maxWidth;

    var totalWidth = kept.fold(
      0.0,
      (width, index) => width + childSizes[children[index]]!.width,
    );
    var startIndex = children.length;
    for (var i = children.length - 1; i >= 0; i--) {
      if (!kept.contains(i)) {
        totalWidth += childSizes[children[i]]!.width;
        if (totalWidth > maxWidth) break;
      }
      startIndex = i;
    }
    var maxHeight = 0.0;

    for (var i = 0; i < children.length; i++) {
      final c = children[i];
      final parentData = c.parentData! as _ActionRowParentData
        ..isVisible = i >= startIndex || kept.contains(i);
      if (parentData.isVisible) {
        final childSize = childSizes[c]!;
        if (childSize.height > maxHeight) {
          maxHeight = childSize.height;
        }
      }
    }

    var fromLeft = 0.0;
    var fromRight = maxWidth;
    for (var i = 0; i < leading; i++) {
      final c = children[i];
      if (!(c.parentData! as _ActionRowParentData).isVisible) continue;
      final childSize = childSizes[c]!;
      (c.parentData! as _ActionRowParentData).offset = Offset(
        fromLeft,
        (maxHeight - childSize.height) / 2,
      );
      fromLeft += childSize.width;
    }
    for (var i = children.length - 1; i >= leading; i--) {
      final c = children[i];
      if (!(c.parentData! as _ActionRowParentData).isVisible) continue;
      final childSize = childSizes[c]!;
      fromRight -= childSize.width;
      (c.parentData! as _ActionRowParentData).offset = Offset(
        fromRight,
        (maxHeight - childSize.height) / 2,
      );
    }

    size = constraints.constrain(Size(maxWidth, maxHeight));
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    var child = firstChild;
    while (child != null) {
      final parentData = child.parentData! as _ActionRowParentData;
      if (parentData.isVisible) {
        context.paintChild(child, parentData.offset + offset);
      }
      child = childAfter(child);
    }
  }

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    for (var child = firstChild; child != null; child = childAfter(child)) {
      final parentData = child.parentData! as _ActionRowParentData;
      if (parentData.isVisible) visitor(child);
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    var child = lastChild;
    while (child != null) {
      final parentData = child.parentData! as _ActionRowParentData;
      if (parentData.isVisible) {
        final isHit = result.addWithPaintOffset(
          offset: parentData.offset,
          position: position,
          hitTest: (result, transformed) {
            return child!.hitTest(result, position: transformed);
          },
        );
        if (isHit) return true;
      }
      child = childBefore(child);
    }
    return false;
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(IntProperty("leading", leading))
      ..add(IterableProperty("kept", kept));
  }
}

/// One action with its key. It lies flat in the row, and only the light under
/// the pointer says that it can be pressed.
class _ActionShortcutButton extends HookConsumerWidget {
  const _ActionShortcutButton({
    required this.action,
    this.quiet = false,
    this.held,
    super.key,
  });

  final ActionShortcut action;

  /// Whether the action steps back behind those that fit the moment.
  final bool quiet;

  /// Set while its keys are held, or came up too soon just now.
  final ActionHold? held;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final running = useState(false);
    Future<void> run(FutureOr<void> Function(WidgetRef) invoke) async {
      running.value = true;
      try {
        await invoke(ref);
      } finally {
        if (context.mounted) running.value = false;
      }
    }

    final content = quiet
        ? context.colors.contentSecondary
        : context.colors.contentPrimary;
    final face = Padding(
      padding: EdgeInsets.symmetric(
        horizontal: context.spacing.space2,
        vertical: context.spacing.space1,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: context.spacing.space2,
        children: [
          if (action.icon case final icon?)
            IconTheme.merge(
              data: IconThemeData(size: ButtonSize.small.icon, color: content),
              child: icon,
            ),
          Flexible(
            child: ButtonLabel(
              text: action.shownLabel,
              rippling: running.value,
              style: Theme.of(context).textTheme.labelMedium!
                  .copyWith(color: content),
            ),
          ),
          CommandKeysDisplay(
            action.command,
            style: KeyStyle.outline(
              foregroundColor: content,
              borderColor: content.withValues(alpha: 0.35),
            ),
          ),
        ],
      ),
    );
    return switch (action.pressInvoke) {
      final invoke? => Pressable(
        tooltip: action.shownDescription,
        color: content,
        radius: ButtonSize.small.radius,
        hold: switch (held?.clock.hold ?? action.heldFor) {
          null => null,
          final hold => PressableHold(
            hold,
            label: action.shownLabel,
            color: action.isDestructive || hold.weight == HoldWeight.permanent
                ? context.colors.danger
                : context.colors.brand,
            elsewhere: held,
          ),
        },
        label: running.value ? "${action.shownLabel}, in progress" : null,
        onPressed: running.value ? null : () => run(invoke),
        child: face,
      ),
      // Only its key does it, so there is nothing to press.
      null => Tooltip(message: action.shownDescription, child: face),
    };
  }
}

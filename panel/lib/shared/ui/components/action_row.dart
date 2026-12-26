import "package:typewriter_panel/typewriter_panel.dart";

/// Teaches the shortcuts that fit what the user is doing right now.
///
/// The action closest to the user stands at the far right, see
/// [compareCloseness]. What works everywhere stands quietly at the left, since
/// it never changes. A narrow row leaves out the furthest actions first, except
/// the one that opens the overview of all of them. On a phone the row is empty.
class ActionRow extends ConsumerWidget {
  const ActionRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final registered = ref.watch(actionShortcutsProvider);
    final mode = ref.watch(activeCommandModeProvider);
    if (context.isMobile || registered.isEmpty) {
      return const SizedBox.shrink();
    }

    bool works(ActionShortcut action) => switch (action.command) {
      ModeCommand(mode: final own) => own == mode,
      _ => true,
    };
    final actions = [
      for (final action in registered.values)
        if (action.show &&
            works(action) &&
            (action.owner == null || action.owner!.currentContext != null))
          action,
    ];
    mergeSort(actions, compare: compareCloseness);
    final everywhere = actions
        .where((action) => action.command.reach == CommandReach.everywhere)
        .length;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        context.spacing.space4,
        context.spacing.space1,
        context.spacing.space4,
        context.spacing.space2,
      ),
      child: _ActionRowLayout(
        leading: everywhere,
        kept: actions.indexWhere(
          (action) => action.command == GeneralCommands.showShortcuts,
        ),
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
                child: _ActionShortcutButton(action: action),
              ),
        ],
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
    duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : 320.ms,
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
/// child on. The child at [kept] always stays, unless that is negative.
class _ActionRowLayout extends MultiChildRenderObjectWidget {
  const _ActionRowLayout({
    required this.leading,
    required this.kept,
    super.children,
  });

  final int leading;
  final int kept;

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

  int _kept;
  int get kept => _kept;
  set kept(int value) {
    if (_kept == value) return;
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

    var totalWidth = kept < 0 ? 0.0 : childSizes[children[kept]]!.width;
    var startIndex = children.length;
    for (var i = children.length - 1; i >= 0; i--) {
      if (i != kept) {
        totalWidth += childSizes[children[i]]!.width;
        if (totalWidth > maxWidth) break;
      }
      startIndex = i;
    }
    var maxHeight = 0.0;

    for (var i = 0; i < children.length; i++) {
      final c = children[i];
      final parentData = c.parentData! as _ActionRowParentData
        ..isVisible = i >= startIndex || i == kept;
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
    for (var i = children.length - 1; i >= max(startIndex, leading); i--) {
      final c = children[i];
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
      ..add(IntProperty("kept", kept));
  }
}

class _ActionShortcutButton extends HookConsumerWidget {
  const _ActionShortcutButton({
    required this.action,
    this.quiet = false,
    super.key,
  });

  final ActionShortcut action;

  /// Whether the action steps back behind those that fit the moment.
  final bool quiet;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = useLoadingButtonController();
    useListenable(controller);
    useEffect(() {
      final invoke = action.pressInvoke;
      controller.bind(
        onPressed: invoke == null ? null : () => invoke(ref),
        onError: (error) {
          if (!context.mounted) return;
          if (ScaffoldMessenger.maybeOf(context) != null) {
            showErrorSnackBar(context, error);
          }
        },
      );
      return null;
    }, [controller, action]);
    final loading = controller.isLoading;
    final hasInvoke = action.pressInvoke != null && !loading;
    final color = quiet
        ? context.colors.contentSecondary
        : Theme.of(context).colorScheme.onSurface;
    final content = Row(
      mainAxisSize: MainAxisSize.min,
      spacing: context.spacing.space2,
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        if (loading)
          const SizedBox.square(
            dimension: 12,
            child: CircularProgressIndicator(
              semanticsLabel: "Loading",
              strokeWidth: 2,
            ),
          )
        else if (action.icon != null)
          action.icon!,
        Flexible(
          child: Text(action.shownLabel, overflow: TextOverflow.ellipsis),
        ),
        CommandKeysDisplay(
          action.command,
          style: quiet
              ? KeyStyle.outline(
                  foregroundColor: color,
                  borderColor: color.withValues(alpha: 0.45),
                )
              : const KeyStyle.solid(),
        ),
      ],
    );

    final pill = AnimatedOpacity(
      duration: 150.ms,
      opacity: loading ? 0.7 : 1.0,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: DefaultTextStyle(
          style: Theme.of(context).textTheme.labelMedium!
              .copyWith(color: color),
          child: IconTheme(
            data: IconThemeData(size: 12, color: color),
            child: content,
          ),
        ),
      ),
    );

    if (!hasInvoke) {
      return Tooltip(message: action.shownDescription, child: pill);
    }

    return Material(
      shape: const StadiumBorder(),
      child: Tooltip(
        message: action.shownDescription,
        child: Semantics(
          button: true,
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: controller.handlePress,
            child: pill,
          ),
        ),
      ),
    );
  }
}

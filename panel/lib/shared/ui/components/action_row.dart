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
      builder: (strength) => Padding(
        padding: EdgeInsets.fromLTRB(
          context.spacing.space4,
          context.spacing.space1,
          context.spacing.space4,
          context.spacing.space2,
        ),
        child: _ActionRowLayout(
          strength: strength,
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

/// Keeps the row in the background of the work, until the pointer or the
/// keyboard comes to it or it is [needed] to show how far a held action is.
class _StepsBack extends HookWidget {
  const _StepsBack({required this.needed, required this.builder});

  static const _back = 0.6;

  final bool needed;
  final Widget Function(_Strength strength) builder;

  @override
  Widget build(BuildContext context) {
    final hovered = useState(false);
    final focused = useState(false);
    final full =
        hovered.value ||
        focused.value ||
        needed ||
        MediaQuery.highContrastOf(context);
    final vsync = useSingleTickerProvider();
    final strength = useMemoized(() => _Strength(vsync, full ? 1 : _back), [
      vsync,
    ]);
    useEffect(() => strength.dispose, [strength]);
    useEffect(() {
      strength.goTo(
        full ? 1 : _back,
        // Who holds a key looks for that action, so it does not wait its turn.
        spread: needed ? Duration.zero : context.motion(280.ms),
        takes: context.motion(full ? 180.ms : 320.ms),
      );
      return null;
    }, [full]);
    return MouseRegion(
      hitTestBehavior: HitTestBehavior.translucent,
      onEnter: (_) => hovered.value = true,
      onExit: (_) => hovered.value = false,
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        includeSemantics: false,
        onFocusChange: (inside) => focused.value = inside,
        child: RepaintBoundary(child: builder(strength)),
      ),
    );
  }
}

/// How strongly each action of the row shows.
///
/// A change starts at the left and runs to the right. One that starts before
/// the last arrived follows it, so the row never turns around halfway.
class _Strength extends ChangeNotifier {
  _Strength(TickerProvider vsync, this._before) {
    _ticker = vsync.createTicker(_tick);
  }

  late final Ticker _ticker;
  Duration _now = Duration.zero;

  /// What all of the row showed before the [_changes].
  double _before;
  final _changes =
      <({double to, Duration at, Duration spread, Duration takes})>[];

  void goTo(double to, {required Duration spread, required Duration takes}) {
    if (to == (_changes.lastOrNull?.to ?? _before)) return;
    if (takes == Duration.zero) return _settle(to);
    if (!_ticker.isActive) {
      _now = Duration.zero;
      unawaited(_ticker.start());
    }
    _changes.add((to: to, at: _now, spread: spread, takes: takes));
  }

  /// The strength at [place], which goes from 0 at the left to 1 at the right.
  double at(double place) {
    var strength = _before;
    for (final (index, change) in _changes.indexed) {
      final start = _startOf(index, place);
      if (_now <= start) break;
      final next = index + 1 < _changes.length
          ? _startOf(index + 1, place)
          : _now;
      final spent = (next < _now ? next : _now) - start;
      final part = spent.inMicroseconds / change.takes.inMicroseconds;
      strength = lerpDouble(
        strength,
        change.to,
        Curves.easeInOut.transform(min(1, part)),
      )!;
    }
    return strength;
  }

  /// When the change at [index] comes to [place], never before an earlier one.
  Duration _startOf(int index, double place) => _changes
      .take(index + 1)
      .map((change) => change.at + change.spread * place)
      .reduce((a, b) => a > b ? a : b);

  void _tick(Duration elapsed) {
    _now = elapsed;
    final last = _changes.last;
    if (_now >= _startOf(_changes.length - 1, 1) + last.takes) {
      return _settle(last.to);
    }
    notifyListeners();
  }

  void _settle(double to) {
    _ticker.stop();
    _changes.clear();
    _before = to;
    notifyListeners();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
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
    required this.strength,
    required this.leading,
    required this.kept,
    super.children,
  });

  final _Strength strength;
  final int leading;
  final Set<int> kept;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderActionRowLayout(strength: strength, leading: leading, kept: kept);

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _RenderActionRowLayout renderObject,
  ) {
    renderObject
      ..strength = strength
      ..leading = leading
      ..kept = kept;
  }
}

class _RenderActionRowLayout extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _ActionRowParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _ActionRowParentData> {
  _RenderActionRowLayout({
    required this._strength,
    required this._leading,
    required this._kept,
  });

  _Strength _strength;
  _Strength get strength => _strength;
  set strength(_Strength value) {
    if (identical(_strength, value)) return;
    if (attached) {
      _strength.removeListener(markNeedsPaint);
      value.addListener(markNeedsPaint);
    }
    _strength = value;
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _strength.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _strength.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  bool get alwaysNeedsCompositing => childCount > 0;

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

  /// The actions that fit, each with how strongly it shows now.
  Iterable<({RenderBox child, double strength})> get _shown {
    final shown = [
      for (var child = firstChild; child != null; child = childAfter(child))
        if ((child.parentData! as _ActionRowParentData).isVisible) child,
    ];
    // By their order, so a change does not wait in the empty middle of the row.
    return shown.mapIndexed(
      (index, child) => (
        child: child,
        strength: _strength.at(index / max(1, shown.length - 1)),
      ),
    );
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    for (final (:child, :strength) in _shown) {
      final at = (child.parentData! as _ActionRowParentData).offset + offset;
      if (strength == 1) {
        context.paintChild(child, at);
      } else {
        context.pushOpacity(
          at,
          Color.getAlphaFromOpacity(strength),
          (context, at) => context.paintChild(child, at),
        );
      }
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
      ..add(IterableProperty("kept", kept))
      ..add(
        IterableProperty("strengths", [
          for (final shown in _shown) shown.strength,
        ]),
      );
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

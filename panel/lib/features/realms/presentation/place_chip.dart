import "package:typewriter_panel/typewriter_panel.dart";

/// The key of a place, as it is on the keyboard now.
class PlaceKey extends StatelessWidget {
  const PlaceKey({required this.index, this.lit = false, super.key});

  final int index;

  /// Whether the person is at the place.
  final bool lit;

  static const _size = 11.0;
  static const _between = 4.0;

  /// The room the key takes. It is nothing once a person took the key away.
  static double widthOf(BuildContext context, int index) {
    final hints = ProviderScope.containerOf(context)
        .read(keyBindingsProvider)
        .hintsOf(PlaceCommands.numbers[index]);
    final caps = hints.map((it) => it.keys.length).maxOrNull ?? 0;
    if (caps == 0) return 0;
    final cap = MediaQuery.textScalerOf(context).scale(_size) + 9;
    return cap * caps + _between * (caps - 1);
  }

  @override
  Widget build(BuildContext context) {
    final color = lit
        ? context.colors.contentPrimary
        : context.colors.contentSecondary;
    return CommandKeysDisplay(
      PlaceCommands.numbers[index],
      size: _size,
      style: KeyStyle.outline(
        foregroundColor: color,
        borderColor: color.withValues(alpha: 0.35),
      ),
    );
  }
}

/// A kept place on a rail: its key, its icon and its name. The highlight of the
/// [GlidingSelection] around it stands behind the one a person is at.
///
/// It can be dragged to another number. [after] stands at its end while a person
/// is at the place or turns to it. The name has that room otherwise.
class PlaceChip extends HookWidget {
  const PlaceChip({
    required this.kept,
    required this.look,
    required this.index,
    required this.current,
    required this.onPressed,
    required this.menu,
    this.aimed = false,
    this.after,
    super.key,
  });

  static double heightOf(BuildContext context) =>
      max(32, MediaQuery.textScalerOf(context).scale(14) * 1.4 + 8);

  final KeptPlace kept;
  final PlaceLook look;
  final int index;
  final bool current;
  final VoidCallback onPressed;
  final List<MenuItem> menu;

  /// Whether letting go now puts something here.
  final bool aimed;
  final Widget? after;

  static const _side = 8.0;
  static const _icon = 16.0;
  static const _between = 7.0;

  /// The room [after] takes.
  static const _after = 24.0;

  static TextStyle _styleOf(BuildContext context) =>
      Theme.of(context).textTheme.labelMedium!
          .copyWith(fontVariations: const [.weight(600)]);

  /// The room for the key with what sets it apart. A phone has no keys to show.
  static double _keyOf(BuildContext context, int index) {
    if (context.isMobile) return 0;
    final width = PlaceKey.widthOf(context, index);
    return width == 0 ? 0 : width + _between;
  }

  /// How wide the chip of [look] would like to be, and the least that still
  /// tells what it is.
  static ({double wanted, double least}) widthsOf(
    BuildContext context,
    PlaceLook look,
    int index, {
    bool after = false,
  }) {
    final painter = TextPainter(
      text: TextSpan(text: look.name, style: _styleOf(context)),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final name = painter.width.ceilToDouble() + 2;
    painter.dispose();
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final around =
        _side * 2 + _icon + _keyOf(context, index) + (after ? _after : 0);
    return (
      wanted: around + _between + min(name, 200 * scale),
      least:
          around -
          (after ? _after : 0) +
          _between +
          min(name, (context.isMobile ? 84 : 58) * scale),
    );
  }

  @override
  Widget build(BuildContext context) {
    final color = look.gone
        ? context.colors.contentDisabled
        : current
        ? context.colors.contentPrimary
        : context.colors.contentSecondary;
    final still = MediaQuery.disableAnimationsOf(context);
    final hovered = useState(false);
    final focused = useState(false);
    final after = current || hovered.value || focused.value ? this.after : null;
    final radius = context.shapes.medium;
    final key = _keyOf(context, index);
    final face = SizedBox(
      height: heightOf(context),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: _side),
        child: Row(
          children: [
            if (key > 0) ...[
              SizedBox(
                width: key - _between,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: PlaceKey(index: index, lit: current),
                ),
              ),
              const SizedBox(width: _between),
            ],
            if (look.gone)
              Icon(Icons.link_off_rounded, size: _icon, color: color)
            else
              ResourceIcon(icon: look.icon, color: look.color, size: _icon),
            const SizedBox(width: _between),
            Expanded(
              child: Text(
                look.name,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.fade,
                style: _styleOf(context).copyWith(
                  color: color,
                  decoration: look.gone ? TextDecoration.lineThrough : null,
                ),
              ),
            ),
            AnimatedContainer(
              duration: still
                  ? Duration.zero
                  : const Duration(milliseconds: 140),
              curve: Curves.easeOutCubic,
              width: after == null ? 0 : _after,
              clipBehavior: Clip.hardEdge,
              decoration: const BoxDecoration(),
              child: after == null
                  ? null
                  : OverflowBox(
                      alignment: Alignment.centerRight,
                      minWidth: _after,
                      maxWidth: _after,
                      child: after,
                    ),
            ),
          ],
        ),
      ),
    );
    final number = index + 1;
    final chip = ContextMenuRegion(
      items: menu,
      child: Pressable(
        radius: radius,
        selected: current,
        label: look.gone ? "${look.name}, deleted" : look.full,
        tooltip: look.gone
            ? "Somebody deleted this. Press to free $number"
            : current
            ? "${look.full}. Press again to go back"
            : look.full,
        command: PlaceCommands.numbers[index],
        onPressed: onPressed,
        child: SelectionMark(
          on: current,
          child: AnimatedContainer(
            duration: still ? Duration.zero : const Duration(milliseconds: 140),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(radius),
              color: context.colors.contentBrand.withValues(
                alpha: aimed ? 0.22 : 0,
              ),
            ),
            child: face,
          ),
        ),
      ),
    );
    if (context.isMobile) return chip;
    return MouseRegion(
      onEnter: (_) => hovered.value = true,
      onExit: (_) => hovered.value = false,
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onFocusChange: (within) => focused.value = within,
        child: PlaceDragSource(kept: kept, look: look, child: chip),
      ),
    );
  }
}

/// Lets a person take [child], a kept place, to another number.
class PlaceDragSource extends StatelessWidget {
  const PlaceDragSource({
    required this.kept,
    required this.look,
    required this.child,
    super.key,
  });

  final KeptPlace kept;
  final PlaceLook look;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final themes = InheritedTheme.capture(
      from: context,
      to: Overlay.of(context, rootOverlay: true).context,
    );
    return Draggable<KeptPlace>(
      data: kept,
      rootOverlay: true,
      maxSimultaneousDrags: 1,
      dragAnchorStrategy: pointerDragAnchorStrategy,
      feedback: Transform.translate(
        offset: const Offset(14, 12),
        child: themes.wrap(
          ResourceDragFeedback(
            label: look.name,
            count: 1,
            icon: look.icon,
            accent: look.color,
          ),
        ),
      ),
      childWhenDragging: Opacity(opacity: 0.35, child: child),
      child: child,
    );
  }
}

/// Takes what a person drags as a place: any resource, wherever it is dragged
/// from, or a place they kept already.
///
/// [aimAt] tells what lies under the pointer, and [builder] gets that while
/// something is held over it. [onPlace] gets it once it is let go.
class PlaceDropArea<T extends Object> extends HookConsumerWidget {
  const PlaceDropArea({
    required this.scope,
    required this.aimAt,
    required this.onPlace,
    required this.builder,
    super.key,
  });

  final AuthoringScope scope;
  final T? Function(Offset global) aimAt;
  final void Function(RealmPlace place, T aim) onPlace;
  final Widget Function(BuildContext context, T? aim) builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final aim = useState<T?>(null);
    RealmPlace? placeOf(Object? held) => switch (held) {
      KeptPlace(:final place) => place,
      GraphDragPayload<ResourceDrag>(:final value, :final canHover)
          when canHover && value.scope == scope && value.group == null =>
        switch (ref.read(workingAuthoringDocumentProvider(scope)).value) {
          final document? => RealmPlace.of(document, value.primary.resourceId),
          null => null,
        },
      _ => null,
    };
    Offset pointerOf(DragTargetDetails<Object> held) => switch (held.data) {
      GraphDragPayload(:final pointer?) => pointer,
      _ => held.offset,
    };
    return DragTarget<Object>(
      onWillAcceptWithDetails: (held) => placeOf(held.data) != null,
      onMove: (held) {
        if (placeOf(held.data) != null) aim.value = aimAt(pointerOf(held));
      },
      onLeave: (_) => aim.value = null,
      onAcceptWithDetails: (held) {
        final place = placeOf(held.data);
        final at = aimAt(pointerOf(held));
        aim.value = null;
        if (place == null || at == null) return;
        if (held.data case final GraphDragPayload<ResourceDrag> offered
            when !offered.claim()) {
          return;
        }
        onPlace(place, at);
      },
      builder: (context, _, _) => builder(context, aim.value),
    );
  }
}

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
/// It can be dragged to another number.
class PlaceChip extends StatelessWidget {
  const PlaceChip({
    required this.kept,
    required this.look,
    required this.index,
    required this.current,
    required this.onPressed,
    required this.menu,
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

  static const side = 8.0;
  static const icon = 16.0;
  static const between = 7.0;

  static TextStyle styleOf(BuildContext context) =>
      Theme.of(context).textTheme.labelMedium!
          .copyWith(fontVariations: const [.weight(600)]);

  /// The room for the key with what sets it apart. A phone has no keys to show.
  static double _keyOf(BuildContext context, int index) {
    if (context.isMobile) return 0;
    final width = PlaceKey.widthOf(context, index);
    return width == 0 ? 0 : width + between;
  }

  /// How wide [name] is in full.
  static double nameWidthOf(BuildContext context, String name) {
    final painter = TextPainter(
      text: TextSpan(text: name, style: styleOf(context)),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final width = painter.width.ceilToDouble() + 2;
    painter.dispose();
    return width;
  }

  /// How wide the chip of [look] is: enough for its name, up to where a very
  /// long one fades out.
  static double widthOf(BuildContext context, PlaceLook look, int index) {
    final name = nameWidthOf(context, look.name);
    final most = MediaQuery.textScalerOf(context).scale(14) / 14 * 180;
    return side * 2 + icon + _keyOf(context, index) + between + min(name, most);
  }

  @override
  Widget build(BuildContext context) {
    final color = look.gone
        ? context.colors.contentDisabled
        : current
        ? context.colors.contentPrimary
        : context.colors.contentSecondary;
    final radius = context.shapes.medium;
    final key = _keyOf(context, index);
    final face = SizedBox(
      height: heightOf(context),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: side),
        child: Row(
          children: [
            if (key > 0) ...[
              SizedBox(
                width: key - between,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: PlaceKey(index: index, lit: current),
                ),
              ),
              const SizedBox(width: between),
            ],
            look.iconOf(context, icon),
            const SizedBox(width: between),
            Expanded(
              child: Text(
                look.name,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.fade,
                style: styleOf(context).copyWith(
                  color: color,
                  decoration: look.gone ? TextDecoration.lineThrough : null,
                ),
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
        child: SelectionMark(on: current, child: face),
      ),
    );
    if (context.isMobile) return chip;
    return PlaceDragSource(kept: kept, look: look, child: chip);
  }
}

/// Lets a person take [child], a kept place, to another number.
class PlaceDragSource extends HookWidget {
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
    final pointer = useValueNotifier<Offset?>(null);
    return Draggable<KeptPlace>(
      data: kept,
      rootOverlay: true,
      maxSimultaneousDrags: 1,
      dragAnchorStrategy: pointerDragAnchorStrategy,
      onDragUpdate: (details) => pointer.value = details.globalPosition,
      feedback: Transform.translate(
        offset: -GraphDragSource.beside,
        child: themes.wrap(
          HeldAside(
            at: pointer,
            anchor: GraphDragSource.beside,
            child: ResourceDragFeedback(
              label: look.name,
              count: 1,
              icon: look.icon,
              accent: look.color,
            ),
          ),
        ),
      ),
      childWhenDragging: Opacity(opacity: 0.35, child: child),
      child: child,
    );
  }
}

/// A place a person holds over a [PlaceDropArea], and what is under it there.
@immutable
class HeldPlace<T extends Object> {
  const HeldPlace({
    required this.place,
    required this.aim,
    required this.at,
    required this.carried,
  });

  final RealmPlace place;
  final T? aim;

  /// Where the pointer is on the screen.
  final Offset at;
  final bool carried;
}

/// Takes what a person drags as a place: any resource, wherever it is dragged
/// from, or a place they kept already.
///
/// [aimAt] tells what lies under the pointer, and [builder] gets that while
/// something is held over it. [onHeld] hears what is held there too, and null
/// once it is gone. [onPlace] gets it once it is let go.
///
/// [HeldPlace.carried] is set for a resource, which can be dropped anywhere. A
/// kept place that gets another number only belongs here.
class PlaceDropArea<T extends Object> extends HookConsumerWidget {
  const PlaceDropArea({
    required this.scope,
    required this.aimAt,
    required this.onPlace,
    required this.builder,
    this.onHeld,
    this.says,
    super.key,
  });

  final AuthoringScope scope;

  /// What letting go does now, for when the place itself has no room to tell.
  final String? says;
  final ValueChanged<HeldPlace<T>?>? onHeld;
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
      GraphDragPayload(:final anchor) => held.offset + anchor,
      _ => held.offset,
    };
    return DragTarget<Object>(
      onWillAcceptWithDetails: (held) => placeOf(held.data) != null,
      onMove: (held) {
        final place = placeOf(held.data);
        if (place == null) return;
        final at = pointerOf(held);
        aim.value = aimAt(at);
        onHeld?.call(
          HeldPlace(
            place: place,
            aim: aim.value,
            at: at,
            carried: held.data is GraphDragPayload,
          ),
        );
      },
      onLeave: (_) {
        aim.value = null;
        onHeld?.call(null);
      },
      onAcceptWithDetails: (held) {
        final place = placeOf(held.data);
        final at = aimAt(pointerOf(held));
        aim.value = null;
        final taken = switch (held.data) {
          final GraphDragPayload<ResourceDrag> offered => offered.claim(),
          _ => true,
        };
        // It still knows how long it was held here.
        if (taken && place != null && at != null) onPlace(place, at);
        onHeld?.call(null);
      },
      builder: (context, _, _) => ReadWhileHolding(
        whole: true,
        says: says,
        child: builder(context, aim.value),
      ),
    );
  }
}

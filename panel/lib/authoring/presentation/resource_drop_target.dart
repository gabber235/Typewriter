import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "resource_drop_target.freezed.dart";

/// How a hovered drop target looks: whether the drag would land, and what
/// it would do.
@freezed
abstract class ResourceDropHover with _$ResourceDropHover {
  const factory ResourceDropHover({
    @Default(false) bool accepted,
    @Default(false) bool rejected,

    /// The hover hint of the single offer, or a count of the offers.
    String? hint,

    /// Whether what a person holds shows the [hint], so the target does not
    /// have to cover its own name with it.
    @Default(false) bool toldInHand,
  }) = _ResourceDropHover;

  const ResourceDropHover._();

  static const idle = ResourceDropHover();

  /// The hint the target has to show itself.
  String? get ownHint => accepted && !toldInHand ? hint : null;

  /// The hint for [offers]: the offer's own hint, or how many there are.
  static String? hintFor(List<DropOffer>? offers) => switch (offers) {
    null || [] => null,
    [final offer] => offer.hint,
    _ => "${offers.length} options",
  };
}

/// Accepts dragged resources of one authoring scope and runs what they offer
/// at the most specific destination: one offer runs directly, several open
/// the drop chooser at the pointer.
///
/// Candidates come from [dropCandidatesProvider], fetched once when the drag
/// starts, so hovering costs no round trips. Link field and group offers need
/// no candidates and are known at once. While candidates load, a target whose
/// resource destinations might still offer an operation stays neutral and
/// accepts; a target with nothing to offer refuses, so the targets around it
/// receive the drag.
///
/// Flutter delivers a drop only to the target that accepted the hover. A
/// target that turns out to have nothing to offer hands the drop to the
/// nearest enclosing [ResourceDropTarget], before claiming it when its offers
/// are known, or after its candidates arrive otherwise. Acceptance is claimed
/// from the gesture once, before any asynchronous work, and only when some
/// target in that chain may still offer something.
class ResourceDropTarget extends ConsumerStatefulWidget {
  const ResourceDropTarget({
    required this.scope,
    required this.destinations,
    required this.builder,
    this.canMutate,
    this.accepts,
    this.ground = false,
    super.key,
  });

  /// A target for exactly one destination.
  ResourceDropTarget.at({
    required AuthoringScope scope,
    required DropDestination destination,
    required Widget Function(BuildContext context, ResourceDropHover hover)
    builder,
    bool Function()? canMutate,
    bool Function(ResourceDrag drag)? accepts,
    Key? key,
  }) : this(
         scope: scope,
         destinations: (_) => [destination],
         builder: builder,
         canMutate: canMutate,
         accepts: accepts,
         key: key,
       );

  final AuthoringScope scope;

  /// Destinations at a global pointer position, most specific first.
  final List<DropDestination> Function(Offset globalPosition) destinations;

  /// Whether the view may edit. Defaults to the Realm editing state.
  final bool Function()? canMutate;

  /// Which drags this looks at. The others are left to what is around it, such
  /// as a list that puts its own lines in another order.
  final bool Function(ResourceDrag drag)? accepts;

  /// Whether what lands here gets a place at the pointer, as on a canvas. What
  /// is held stays over it, where it otherwise leaves the target free to read.
  final bool ground;
  final Widget Function(BuildContext context, ResourceDropHover hover) builder;

  @override
  ConsumerState<ResourceDropTarget> createState() => _ResourceDropTargetState();
}

class _ResourceDropTargetState extends ConsumerState<ResourceDropTarget> {
  GraphDragPayload<ResourceDrag>? _hovered;

  /// What was let go here and did not land yet.
  GraphDragPayload<ResourceDrag>? _landing;

  void _observeHover(GraphDragPayload<ResourceDrag>? value) {
    if (identical(_hovered, value)) return;
    _hovered?.removeListener(_refreshHover);
    _hovered = value;
    value?.addListener(_refreshHover);
  }

  void _refreshHover() {
    if (!mounted) return;
    setState(() {
      final current = _hovered;
      if (current != null && !current.canHover) _observeHover(null);
    });
  }

  @override
  void dispose() {
    _hovered?.removeListener(_refreshHover);
    super.dispose();
  }

  bool _canMutate() => mounted && (widget.canMutate?.call() ?? true);

  bool _eligible(GraphDragPayload<ResourceDrag> offered) =>
      offered.canHover &&
      offered.value.scope == widget.scope &&
      (widget.accepts?.call(offered.value) ?? true) &&
      _canMutate();

  /// Offers at the pointer, or null while candidates load and a resource
  /// destination might still offer an operation. Failed candidates still
  /// allow link and group drops, which need no round trip.
  List<DropOffer>? _offers(
    AsyncValue<DropCandidateIndex> candidates,
    AuthoringDocument? document,
    GraphDragPayload<ResourceDrag> offered,
    Offset pointer,
  ) {
    if (document == null) return null;
    final destinations = widget.destinations(pointer);
    return switch (candidates) {
      AsyncValue(:final value?) => value.offersFor(destinations, document),
      AsyncValue(hasError: true) => DropCandidateIndex(
        drag: offered.value,
        byOperation: const {},
      ).offersFor(destinations, document),
      _ => offered.value.pendingOffersFor(destinations, document),
    };
  }

  List<DropOffer>? _readOffers(
    GraphDragPayload<ResourceDrag> offered,
    Offset pointer,
  ) => _offers(
    ref.read(dropCandidatesProvider(offered.value)),
    ref.read(workingAuthoringDocumentProvider(widget.scope)).value,
    offered,
    pointer,
  );

  _ResourceDropTargetState? get _enclosing => context
      .getInheritedWidgetOfExactType<_EnclosingResourceDropTarget>()
      ?.target;

  /// Accepts a drop Flutter delivered to this target, or hands it to the
  /// enclosing target when this one has nothing to offer. Claims the gesture
  /// only while an offer is known or may still arrive, and returns whether
  /// this target claimed it.
  bool _accept(GraphDragPayload<ResourceDrag> offered, Offset pointer) {
    final offers = _eligible(offered)
        ? _readOffers(offered, pointer)
        : const <DropOffer>[];
    if (offers != null && offers.isEmpty) {
      _enclosing?._accept(offered, pointer);
      return false;
    }
    final destinations = {
      for (
        _ResourceDropTargetState? target = this;
        target != null;
        target = target._enclosing
      )
        target: target.widget.destinations(pointer),
    };
    if (!offered.claim()) return false;
    _landing = offered;
    // Claim is the handoff. Do not check hover phase after an await.
    unawaited(_dropClaimed(offered, pointer, destinations));
    return true;
  }

  Future<void> _dropClaimed(
    GraphDragPayload<ResourceDrag> offered,
    Offset pointer,
    Map<_ResourceDropTargetState, List<DropDestination>> destinations,
  ) async {
    try {
      for (final MapEntry(key: target, value: places) in destinations.entries) {
        if (!target.mounted) return;
        if (!identical(target, this) && !target._takes(offered.value)) continue;
        if (await target._drop(offered.value, pointer, places)) return;
      }
    } finally {
      if (mounted) {
        setState(() {
          if (identical(_landing, offered)) _landing = null;
          if (identical(_hovered, offered)) _observeHover(null);
        });
      }
    }
  }

  /// Whether this may take [drag] from a target inside it that offers nothing.
  bool _takes(ResourceDrag drag) => drag.scope == widget.scope && _canMutate();

  /// Runs what [drag] offers at the [destinations] below [pointer] once its
  /// candidates are known. Returns false when this target offers nothing.
  Future<bool> _drop(
    ResourceDrag drag,
    Offset pointer,
    List<DropDestination> destinations,
  ) async {
    final candidates = ref.listenManual(
      dropCandidatesProvider(drag),
      (_, _) {},
    );
    try {
      DropCandidateIndex index;
      try {
        index = await ref.read(dropCandidatesProvider(drag).future);
      } on Object {
        index = DropCandidateIndex(drag: drag, byOperation: const {});
      }
      if (!mounted) return true;
      final document = ref
          .read(workingAuthoringDocumentProvider(widget.scope))
          .value;
      if (document == null || !_canMutate()) return true;
      final offers = index.offersFor(destinations, document);
      if (offers.isEmpty) return false;
      final chosen = switch (offers) {
        [final offer] => offer,
        _ => await showDropChooser(context, pointer, offers),
      };
      if (chosen == null || !mounted) return true;
      await chosen.run(ref, drag, canMutate: _canMutate);
      return true;
    } finally {
      candidates.close();
    }
  }

  @override
  Widget build(BuildContext context) {
    final hovered = _hovered;
    List<DropOffer>? offers;
    if (hovered != null && _eligible(hovered)) {
      offers = _offers(
        ref.watch(dropCandidatesProvider(hovered.value)),
        ref.watch(workingAuthoringDocumentProvider(widget.scope)).value,
        hovered,
        hovered.pointer ?? Offset.zero,
      );
    }

    return _EnclosingResourceDropTarget(
      target: this,
      child: _buildTarget(offers),
    );
  }

  Widget _buildTarget(List<DropOffer>? offers) =>
      DragTarget<GraphDragPayload<ResourceDrag>>(
        onWillAcceptWithDetails: (details) {
          final offered = details.data;
          if (!_eligible(offered)) return false;
          if (!identical(_hovered, offered)) {
            setState(() => _observeHover(offered));
          }
          final known = _readOffers(offered, offered.pointer ?? details.offset);
          return known == null || known.isNotEmpty;
        },
        onLeave: (offered) {
          if (mounted && identical(_hovered, offered)) {
            setState(() => _observeHover(null));
          }
        },
        onAcceptWithDetails: (details) {
          final offered = details.data;
          if (!_accept(offered, offered.pointer ?? details.offset) &&
              identical(_hovered, offered)) {
            setState(() => _observeHover(null));
          }
        },
        builder: (context, accepted, rejected) => HookBuilder(
          builder: (context) {
            useListenable(
              Listenable.merge([
                ...accepted.nonNulls,
                ...rejected.whereType<GraphDragPayload<ResourceDrag>>(),
              ]),
            );
            final accepting = accepted.nonNulls.any(
              (offered) => identical(_hovered, offered) && _eligible(offered),
            );
            final lands = accepting && offers != null && offers.isNotEmpty;
            final hint = accepting ? ResourceDropHover.hintFor(offers) : null;
            final target = widget.builder(
              context,
              ResourceDropHover(
                accepted: _landing != null || lands,
                rejected:
                    rejected.whereType<GraphDragPayload<ResourceDrag>>().any(
                      (offered) =>
                          offered.canHover &&
                          (widget.accepts?.call(offered.value) ?? true),
                    ) ||
                    accepting && offers != null && offers.isEmpty,
                hint: hint,
                toldInHand: !widget.ground && !(_hovered?.overGraph ?? false),
              ),
            );
            return widget.ground
                ? target
                : ReadWhileHolding(active: lands, says: hint, child: target);
          },
        ),
      );
}

/// Lets a nested [ResourceDropTarget] hand drops it cannot use to the target
/// around it.
class _EnclosingResourceDropTarget extends InheritedWidget {
  const _EnclosingResourceDropTarget({
    required this.target,
    required super.child,
  });

  final _ResourceDropTargetState target;

  @override
  bool updateShouldNotify(_EnclosingResourceDropTarget oldWidget) =>
      target != oldWidget.target;
}

/// Outlines a drop target that is not a resource item, and shows the hint of
/// what a drop would do.
class ResourceDropHighlight extends StatelessWidget {
  const ResourceDropHighlight({
    required this.hover,
    required this.child,
    super.key,
  });

  final ResourceDropHover hover;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final color = hover.rejected
        ? Theme.of(context).colorScheme.error
        : context.colors.contentBrand;
    final shows = hover.accepted || hover.rejected;
    return Semantics(
      label: hover.hint,
      // Also what refuses says which one it is.
      child: ReadWhileHolding(
        active: hover.rejected,
        child: Stack(
          fit: StackFit.passthrough,
          clipBehavior: Clip.none,
          children: [
            AnimatedContainer(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 140),
              foregroundDecoration: BoxDecoration(
                borderRadius: context.shapes.mediumBorderRadius,
                color: color.withValues(alpha: shows ? 0.10 : 0),
                border: Border.all(
                  width: 2,
                  color: color.withValues(alpha: shows ? 1 : 0),
                ),
              ),
              child: child,
            ),
            if (hover.ownHint case final hint?)
              PositionedDirectional(
                top: context.spacing.space1,
                end: context.spacing.space1,
                child: IgnorePointer(child: DropHintChip(hint: hint)),
              ),
          ],
        ),
      ),
    );
  }
}

/// Lets a person pick one of several drop offers. Arrow keys move between
/// offers, Enter runs one and Escape cancels.
class DropChooser extends StatelessWidget {
  const DropChooser({required this.offers, required this.onChoose, super.key});

  final List<DropOffer> offers;

  /// Receives the chosen offer, or null to cancel.
  final ValueChanged<DropOffer?> onChoose;

  @override
  Widget build(BuildContext context) => RegisteredActionShortcuts(
    shortcuts: [
      ActionShortcut(
        command: NavigationCommands.dismiss,
        priority: 0,
        onInvoke: (_) => onChoose(null),
      ),
    ],
    child: ChoiceMenu(
      searchable: false,
      width: 260,
      sections: [
        ChoiceMenuSection(
          title: "Drop to",
          entries: [
            for (final offer in offers)
              ChoiceMenuEntry(
                label: offer.label,
                icon: offer.icon.isEmpty ? null : Icones(offer.icon, size: 18),
                onSelected: () => onChoose(offer),
              ),
          ],
        ),
      ],
    ),
  );
}

/// Shows the [DropChooser] at the global [position] and returns the chosen
/// offer, or null when dismissed.
Future<DropOffer?> showDropChooser(
  BuildContext context,
  Offset position,
  List<DropOffer> offers,
) => showMenuAt(
  context,
  position,
  label: "Cancel drop",
  builder: (context) => DropChooser(
    offers: offers,
    onChoose: (offer) => Navigator.of(context).pop(offer),
  ),
);

/// The avatar of a dragged resource outside a graph: its name, and how many
/// resources the drag carries.
class ResourceDragFeedback extends StatelessWidget {
  const ResourceDragFeedback({
    required this.label,
    required this.count,
    this.icon,
    this.accent,
    super.key,
  });

  final String label;
  final int count;
  final skir.Icon? icon;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final color = context.isDarkMode
        ? context.colors.surfaceRaised
        : context.colors.surface;
    final corners = context.shapes.mediumBorderRadius;
    BoxDecoration card({required double shadow}) => BoxDecoration(
      color: color,
      borderRadius: corners,
      boxShadow: [
        BoxShadow(
          color: context.colors.shadow.withValues(alpha: shadow),
          blurRadius: 18,
          offset: const Offset(0, 6),
        ),
      ],
    );
    return Material(
      type: MaterialType.transparency,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // Another card behind it tells that more come along.
          if (count > 1)
            Positioned.fill(
              child: Transform.translate(
                offset: const Offset(4, 5),
                child: DecoratedBox(decoration: card(shadow: 0.10)),
              ),
            ),
          DecoratedBox(
            decoration: card(shadow: 0.18),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 280),
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: context.spacing.space3,
                  vertical: context.spacing.space2,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: context.spacing.space2,
                  children: [
                    ResourceIcon(
                      icon: icon,
                      color: accent ?? context.colors.contentSecondary,
                      size: 18,
                    ),
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelLarge,
                      ),
                    ),
                    if (count > 1) ResourceDragCount(count),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// How many things a drag takes along.
class ResourceDragCount extends StatelessWidget {
  const ResourceDragCount(this.count, {super.key});

  final int count;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: ShapeDecoration(
      color: context.colors.contentBrand,
      shape: const StadiumBorder(),
    ),
    child: Padding(
      padding: EdgeInsets.symmetric(horizontal: context.spacing.space2),
      child: Text(
        "$count",
        style: Theme.of(context).textTheme.labelLarge!.copyWith(
          color: context.colors.surface,
          fontVariations: const [.weight(700)],
        ),
      ),
    ),
  );
}

/// Makes [child] draggable as [drag].
///
/// What a person takes stays what they see until they let it go, on whatever
/// page that is and whether or not this is still there. That is the thing
/// itself when [look] draws it, with the size it has on screen, and otherwise a
/// [ResourceDragFeedback]. Over a graph that has it, the graph moves it.
class ResourceDragSource extends HookConsumerWidget {
  const ResourceDragSource({
    required this.drag,
    required this.enabled,
    required this.child,
    this.look,
    this.standIn,
    super.key,
  });

  final ResourceDrag drag;
  final bool enabled;
  final Widget child;

  /// Draws what is dragged as large as this is. It is asked once, when a person
  /// takes it.
  final Widget Function(BuildContext context, Size size)? look;

  /// What goes along without a [look], when it is not a resource that has a name
  /// of its own.
  final Widget? standIn;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dragSource = useGraphDragSource(context, drag);
    final offered = dragSource.payload;
    final inHand = ref.watch(resourceInHandProvider.notifier);
    useListenable(offered);
    final finger = useRef(0);
    final taken = useRef<Widget?>(null);
    // A drag cannot outlive the source's mutation access.
    useEffect(() {
      if (enabled || !offered.isDragging) return null;
      // Ending notifies the graph, which must not rebuild during this build.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (offered.isDragging) dragSource.end(offered);
      });
      return null;
    }, [enabled]);
    final look = this.look;
    // What a person holds is the thing itself, so only its shape stays behind,
    // and that of all it takes along.
    final lifted = look != null;
    final held = lifted ? ref.watch(resourceInHandProvider) : null;
    useListenable(held);
    if (!enabled) return child;
    final gone =
        held != null &&
        held.isDragging &&
        !held.onGraph &&
        held.value.scope == drag.scope &&
        held.value.subjects.contains(drag.primary.resourceId);
    final themes = InheritedTheme.capture(
      from: context,
      to: Overlay.of(context, rootOverlay: true).context,
    );
    final providers = ProviderScope.containerOf(context);
    final source = Draggable<GraphDragPayload<ResourceDrag>>(
      data: offered,
      key: ObjectKey(offered),
      maxSimultaneousDrags: 1,
      dragAnchorStrategy: (widget, context, position) {
        final box = context.findRenderObject()! as RenderBox;
        taken.value = look == null
            ? standIn ?? _DraggedCard(offered.value)
            // As large as it was on screen, also when a canvas is zoomed.
            : SizedBox.fromSize(
                size: box.size * GraphDragSource.scaleOf(box),
                child: FittedBox(
                  fit: BoxFit.fill,
                  child: SizedBox.fromSize(
                    size: box.size,
                    child: look(context, box.size),
                  ),
                ),
              );
        return dragSource.anchor(
          offered,
          widget,
          context,
          position,
          asItself: lifted,
        );
      },
      rootOverlay: true,
      onDragStarted: () {
        dragSource.begin(offered, finger: finger.value);
        inHand.take(offered, from: providers);
      },
      // Only heard while this is still there, and nothing else needs it.
      onDragEnd: (details) {
        if (lifted) CardLetGo(details.offset + offered.aside).dispatch(context);
        dragSource.end(offered);
      },
      feedback: HookBuilder(
        builder: (context) {
          final shown = useRef(taken.value).value;
          useListenable(offered);
          if (shown == null || !offered.isDragging || offered.onGraph) {
            return const SizedBox.shrink();
          }
          return themes.wrap(
            UncontrolledProviderScope(
              container: providers,
              child: ExcludeFocus(
                child: HeldAside(
                  at: offered.at,
                  anchor: offered.anchor,
                  returns: offered.overGraph,
                  onAside: (by) => offered.aside = by,
                  child: shown,
                ),
              ),
            ),
          );
        },
      ),
      childWhenDragging: Opacity(
        // On its graph it is itself what moves, not a copy left behind.
        opacity: offered.onGraph || lifted || !offered.isDragging ? 1 : .45,
        child: ShapeLeftBehind(gone: gone, child: child),
      ),
      child: Opacity(
        opacity: 1,
        child: ShapeLeftBehind(gone: gone, child: child),
      ),
    );
    return Listener(
      onPointerDown: (event) => finger.value = event.pointer,
      child: source,
    );
  }
}

/// The small card of what is drawn as a line or not at all.
class _DraggedCard extends ConsumerWidget {
  const _DraggedCard(this.drag);

  final ResourceDrag drag;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appearance = ref.watch(
      resourceAppearanceProvider(drag.scope, drag.primary.resourceId),
    );
    return ResourceDragFeedback(
      label: appearance?.name ?? "Resource",
      icon: appearance?.icon,
      accent: appearance?.accentColor,
      count: drag.subjects.length,
    );
  }
}

import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "place_bar.g.dart";

/// One step of a trail, such as the library, a book or a chapter.
@immutable
class PlaceStep {
  const PlaceStep(this.label, {this.icon, this.color, this.onPressed});

  final String label;
  final skir.Icon? icon;
  final Color? color;

  /// Null for the place that is open and for a chapter, which has no page.
  final VoidCallback? onPressed;
}

/// Counts how often a person asked for what they opened last with the
/// keyboard. The bar of the open place answers with its menu.
@riverpod
class RecentAsked extends _$RecentAsked {
  @override
  int build(AuthoringScope scope) => 0;

  void ask() => state++;
}

void _stepAlong(WidgetRef ref, AuthoringScope scope, int by) {
  final way = ref.read(realmJourneyProvider(scope));
  final target = by < 0 ? way.before : way.after;
  if (target == null) return;
  ref.read(realmJourneyProvider(scope).notifier).step(by);
  unawaited(ref.read(realmSurfaceNavigationProvider).open(scope, target));
}

/// Lets a person go around in a Realm with the keyboard wherever they are in
/// [child]: on the page as well as beside it.
class PlaceShortcuts extends ConsumerWidget {
  const PlaceShortcuts({
    required this.scope,
    required this.enabled,
    required this.child,
    super.key,
  });

  final AuthoringScope? scope;
  final bool enabled;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      RegisteredActionShortcuts(
        shortcuts: switch (scope) {
          final scope? when enabled => _shortcuts(ref, scope),
          _ => const [],
        },
        child: child,
      );

  List<ActionShortcut> _shortcuts(WidgetRef ref, AuthoringScope scope) {
    final way = ref.watch(realmJourneyProvider(scope));
    final open = ref.watch(routedResourceProvider(scope));
    final above = ref.watch(
      workingAuthoringDocumentProvider(scope).select((document) {
        final trail = open == null ? null : document.value?.surfaceTrail(open);
        return trail == null || trail.length < 2
            ? null
            : trail[trail.length - 2];
      }),
    );
    return [
      if (way.before != null)
        ActionShortcut(
          command: PlaceCommands.back,
          priority: 0,
          onInvoke: (ref) => _stepAlong(ref, scope, -1),
        ),
      if (way.after != null)
        ActionShortcut(
          command: PlaceCommands.forward,
          priority: 0,
          onInvoke: (ref) => _stepAlong(ref, scope, 1),
        ),
      if (above != null)
        ActionShortcut(
          command: PlaceCommands.up,
          priority: 0,
          onInvoke: (ref) => unawaited(
            ref.read(realmSurfaceNavigationProvider).open(scope, above),
          ),
        ),
      if (open != null)
        ActionShortcut(
          command: PlaceCommands.recent,
          priority: 0,
          onInvoke: (ref) =>
              ref.read(recentAskedProvider(scope).notifier).ask(),
        ),
    ];
  }
}

/// Where a person is and the way around from there: back, forward, each place
/// above this one and what they opened last.
class PlaceBar extends HookConsumerWidget {
  const PlaceBar({required this.scope, required this.resource, super.key});

  final AuthoringScope scope;
  final skir.ResourceId resource;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recentKey = useGlobalKey();
    final document = ref.watch(workingAuthoringDocumentProvider(scope)).value;
    if (document == null || document.entry(resource) == null) {
      return const SizedBox.shrink();
    }
    void open(skir.ResourceId target) =>
        unawaited(ref.read(realmSurfaceNavigationProvider).open(scope, target));
    final way = ref.watch(realmJourneyProvider(scope));
    final before = way.before;
    final after = way.after;
    void step(int by) => _stepAlong(ref, scope, by);
    final trail = document.surfaceTrail(resource);
    final issues = ref.watch(resourceIssuesProvider(scope)).value;
    final creations = ref.watch(
      resourceCreationFieldsProvider(scope, resource),
    );

    Future<void> showRecent() async {
      final box = recentKey.currentContext?.findRenderObject();
      if (box is! RenderBox) return;
      final chosen = await showMenuAt<skir.ResourceId>(
        context,
        box.localToGlobal(box.size.bottomLeft(Offset.zero)),
        label: "Stay here",
        builder: (context) => _RecentMenu(
          scope: scope,
          current: resource,
          onChosen: (id) => Navigator.of(context).pop(id),
        ),
      );
      if (chosen != null && context.mounted) open(chosen);
    }

    ref.listen(recentAskedProvider(scope), (_, _) {
      if (ref.read(routedResourceProvider(scope)) == resource) {
        unawaited(showRecent());
      }
    });

    return ResourceDropTarget.at(
      scope: scope,
      destination: DropDestination.resource(resource),
      builder: (context, hover) => ResourceDropHighlight(
        hover: hover,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: context.spacing.space2,
              vertical: context.spacing.space1,
            ),
            child: Row(
              children: [
                if (!context.isMobile) ...[
                  Button.icon(
                    label: "Back",
                    command: PlaceCommands.back,
                    icon: const Icon(Icons.arrow_back_rounded),
                    onPressed: before == null ? null : () => step(-1),
                  ),
                  Button.icon(
                    label: "Forward",
                    command: PlaceCommands.forward,
                    icon: const Icon(Icons.arrow_forward_rounded),
                    onPressed: after == null ? null : () => step(1),
                  ),
                ],
                Button.icon(
                  key: recentKey,
                  label: "Opened last",
                  command: PlaceCommands.recent,
                  icon: const Icon(Icons.schedule_rounded),
                  onPressed: () => unawaited(showRecent()),
                ),
                SizedBox(width: context.spacing.space2),
                Expanded(
                  child: PlaceTrail(steps: _steps(document, trail, open)),
                ),
                ResourceIssueBadge(
                  issues: issues?.about(resource) ?? const [],
                  checking: issues?.checking ?? true,
                  unavailable: issues?.unavailable ?? false,
                ),
                for (final creation in creations.skip(1))
                  Button(
                    label: creation.label,
                    icon: const Icon(Icons.add_rounded),
                    onPressed: () => ref.createSelectedResource(
                      context: context,
                      type: creation.type,
                      owner: creation.owner,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// The owners of the open place with the chapters of each in between.
  List<PlaceStep> _steps(
    AuthoringDocument document,
    List<skir.ResourceId> trail,
    void Function(skir.ResourceId) open,
  ) {
    final steps = <PlaceStep>[];
    for (final (index, id) in trail.indexed) {
      final shape = index == 0
          ? null
          : OutlineShape.of(document, trail[index - 1]);
      final path = shape == null ? null : document.textAt(id, shape.folder);
      steps.addAll([
        for (final chapter in (path ?? "").split("."))
          if (chapter.isNotEmpty) PlaceStep(chapter.readable),
      ]);
      final record = document.resource(id);
      if (record == null) continue;
      final look = document.catalog.appearanceOf(record);
      steps.add(
        PlaceStep(
          look.name,
          icon: look.icon,
          color: look.accentColor,
          onPressed: id == resource ? null : () => open(id),
        ),
      );
    }
    return steps;
  }
}

/// The [steps] on one line. When they do not fit, those in the middle fold
/// into a menu: the first tells the area, the last ones tell the place. With
/// little room only the open place stays.
class PlaceTrail extends StatelessWidget {
  const PlaceTrail({required this.steps, super.key});

  final List<PlaceStep> steps;

  static const _between = 18.0;
  static const _icon = 24.0;
  static const _around = 12.0;

  /// The menu of the steps that do not fit, an icon button.
  static const _fold = 40.0;

  /// The open place, the [last], stands out from the way to it.
  static TextStyle _faceOf(TextStyle style, {required bool last}) =>
      style.copyWith(fontVariations: [.weight(last ? 650 : 500)]);

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.labelLarge!;
    final scaler = MediaQuery.textScalerOf(context);
    double widthOf(PlaceStep step) {
      final painter = TextPainter(
        text: TextSpan(
          text: step.label,
          style: _faceOf(style, last: step == steps.last),
        ),
        textDirection: Directionality.of(context),
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      final width = painter.width.ceilToDouble();
      painter.dispose();
      return width + _around + (step.icon == null ? 0 : _icon);
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final widths = steps.map(widthOf).toList();
        var folded = 0;
        double needed() =>
            widths.first +
            (steps.length == 1 ? 0 : widths.skip(1 + folded).sum) +
            (folded == 0 ? 0 : _fold) +
            _between * (steps.length - folded);
        while (folded < steps.length - 2 && needed() > constraints.maxWidth) {
          folded++;
        }
        final onlyLast = steps.length > 1 && needed() > constraints.maxWidth;
        final hidden = onlyLast
            ? steps.sublist(0, steps.length - 1)
            : steps.sublist(1, 1 + folded);
        final shown = [
          if (!onlyLast) steps.first,
          ...steps.skip(onlyLast ? steps.length - 1 : 1 + folded),
        ];
        // Shares would shorten a long name while there is room for all of it.
        final fits = needed() <= constraints.maxWidth;
        final parts = <Widget>[
          for (final step in shown)
            if (_TrailStep(step: step, style: style, last: step == shown.last)
                case final face)
              if (fits)
                face
              else
                Flexible(flex: step == shown.last ? 3 : 1, child: face),
        ];
        if (hidden.isNotEmpty) {
          parts.insert(onlyLast ? 0 : 1, _FoldedSteps(steps: hidden));
        }
        return Row(
          children: [
            for (final (index, part) in parts.indexed) ...[
              if (index > 0) const _TrailMark(),
              part,
            ],
          ],
        );
      },
    );
  }
}

class _TrailMark extends StatelessWidget {
  const _TrailMark();

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Icon(
      Icons.chevron_right_rounded,
      size: PlaceTrail._between,
      color: context.colors.contentSecondary,
    ),
  );
}

class _TrailStep extends StatelessWidget {
  const _TrailStep({
    required this.step,
    required this.style,
    required this.last,
  });

  final PlaceStep step;
  final TextStyle style;

  /// Whether this is the open place, which names the page.
  final bool last;

  @override
  Widget build(BuildContext context) {
    final color = last
        ? context.colors.contentPrimary
        : context.colors.contentSecondary;
    final face = Padding(
      padding: EdgeInsets.symmetric(
        horizontal: 6,
        vertical: context.spacing.space1,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (step.icon != null) ...[
            ResourceIcon(icon: step.icon, color: step.color, size: 18),
            const SizedBox(width: 6),
          ],
          Flexible(
            child: Text(
              step.label,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
              style: PlaceTrail._faceOf(
                style,
                last: last,
              ).copyWith(color: color),
            ),
          ),
        ],
      ),
    );
    if (last) return Semantics(header: true, child: face);
    if (step.onPressed == null) return face;
    return Pressable(
      radius: context.shapes.small,
      onPressed: step.onPressed,
      child: face,
    );
  }
}

class _FoldedSteps extends StatelessWidget {
  const _FoldedSteps({required this.steps});

  final List<PlaceStep> steps;

  @override
  Widget build(BuildContext context) => ContextMenuRegion(
    enableGestures: false,
    items: [
      for (final step in steps)
        MenuItem(
          label: step.label,
          icon: step.icon == null
              ? const Icon(Icons.folder_outlined)
              : ResourceIcon(icon: step.icon, color: step.color),
          onPressed: step.onPressed,
        ),
    ],
    builder: (context, menu, _) => Button.icon(
      label: "Show ${steps.length} more",
      icon: const Icon(Icons.more_horiz_rounded),
      onPressed: ContextMenuRegion.onPress(menu),
    ),
  );
}

/// What a person opened last, with where each of them belongs.
class _RecentMenu extends ConsumerWidget {
  const _RecentMenu({
    required this.scope,
    required this.current,
    required this.onChosen,
  });

  final AuthoringScope scope;
  final skir.ResourceId current;
  final ValueChanged<skir.ResourceId> onChosen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final document = ref.watch(workingAuthoringDocumentProvider(scope)).value;
    final entries = <ChoiceMenuEntry>[];
    for (final place in ref.watch(recentPlacesProvider(scope))) {
      if (entries.length == 20) break;
      if (place.resource == current) continue;
      final record = document?.resource(place.resource);
      if (document == null || record == null) continue;
      final look = document.catalog.appearanceOf(record);
      final trail = document.surfaceTrail(place.resource);
      final owner = trail.length < 2
          ? null
          : document.resource(trail[trail.length - 2]);
      entries.add(
        ChoiceMenuEntry(
          label: look.name,
          icon: ResourceIcon(icon: look.icon, color: look.accentColor),
          detail: owner == null
              ? null
              : Text(
                  document.catalog.appearanceOf(owner).name,
                  style: Theme.of(context).textTheme.bodySmall!
                      .copyWith(color: context.colors.contentSecondary),
                ),
          onSelected: () => onChosen(place.resource),
        ),
      );
    }
    return ChoiceMenu(
      searchHint: "Search what you opened",
      emptyMessage: "Books and pages you open show up here",
      width: 360,
      sections: [ChoiceMenuSection(entries: entries)],
    );
  }
}

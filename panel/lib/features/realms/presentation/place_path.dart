import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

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

/// Where the open place belongs, below the page. It lies quietly there until a
/// person turns to it, and it takes what is dropped on the page itself.
class PlacePath extends HookConsumerWidget {
  const PlacePath({required this.scope, required this.resource, super.key});

  final AuthoringScope scope;
  final skir.ResourceId resource;

  static double heightOf(BuildContext context) =>
      max(30, MediaQuery.textScalerOf(context).scale(14) * 1.4 + 10);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final near = useState(false);
    final focused = useState(false);
    final document = ref.watch(workingAuthoringDocumentProvider(scope)).value;
    if (document == null || document.entry(resource) == null) {
      return const SizedBox.shrink();
    }
    void open(skir.ResourceId target) => unawaited(
      ref
          .read(placeTravelProvider(scope).notifier)
          .go(RealmPlace(open: target)),
    );
    final board = ref.watch(placeFormProvider) == PlaceForm.board;
    return ResourceDropTarget.at(
      scope: scope,
      destination: DropDestination.resource(resource),
      builder: (context, hover) => ResourceDropHighlight(
        hover: hover,
        child: SizedBox(
          height: heightOf(context),
          child: MouseRegion(
            onEnter: (_) => near.value = true,
            onExit: (_) => near.value = false,
            child: Focus(
              canRequestFocus: false,
              skipTraversal: true,
              onFocusChange: (on) => focused.value = on,
              child: Row(
                children: [
                  if (board) ...[
                    SizedBox(width: context.spacing.space1),
                    PlaceWay(scope: scope, resource: resource),
                    PlaceBoardButton(scope: scope),
                  ],
                  SizedBox(width: context.spacing.space1),
                  Expanded(
                    child: AnimatedOpacity(
                      opacity: near.value || focused.value ? 1 : 0.75,
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : const Duration(milliseconds: 160),
                      child: PlaceTrail(
                        steps: _steps(
                          document,
                          document.surfaceTrail(resource),
                          open,
                        ),
                      ),
                    ),
                  ),
                  if (board) PlaceExtras(scope: scope, resource: resource),
                ],
              ),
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
          // The way there is only words, so the place itself stands out.
          icon: id == resource ? look.icon : null,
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

  static const _between = 14.0;
  static const _icon = 20.0;
  static const _around = 12.0;

  /// The menu of the steps that do not fit, an icon button for a finger.
  static const _fold = 44.0;

  /// The open place, the [last], stands out from the way to it.
  static TextStyle _faceOf(TextStyle style, {required bool last}) =>
      style.copyWith(fontVariations: [.weight(last ? 650 : 500)]);

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.labelMedium!;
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
            ResourceIcon(icon: step.icon, color: step.color, size: 14),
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
      size: ButtonSize.small,
      label: "Show ${steps.length} more",
      icon: const Icon(Icons.more_horiz_rounded),
      onPressed: ContextMenuRegion.onPress(menu),
    ),
  );
}

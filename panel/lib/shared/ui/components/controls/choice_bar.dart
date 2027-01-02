import "package:typewriter_panel/typewriter_panel.dart";

/// Shows every choice next to each other, with one piece lying on the picked
/// one.
///
/// It is one stop for the keyboard. The arrow keys left and right move the
/// piece, everything else goes on to the next control. The piece can also be
/// dragged.
class ChoiceBar<T extends Object> extends HookWidget {
  const ChoiceBar({
    required this.choices,
    required this.selected,
    required this.onSelected,
    this.enabled = true,
    this.semanticLabel,
    this.focusNode,
    this.fill,
    this.padding,
    this.radius,
    super.key,
  });

  final List<Choice<T>> choices;

  /// The picked value, or null when nothing is picked yet.
  final T? selected;
  final ValueChanged<T> onSelected;
  final bool enabled;

  /// What the choice is about, for a screen reader.
  final String? semanticLabel;
  final FocusNode? focusNode;
  final Color? fill;

  /// The room around each choice.
  final EdgeInsetsGeometry? padding;
  final BorderRadius? radius;

  static const _edge = 3.0;

  static EdgeInsets _paddingOf(BuildContext context) => EdgeInsets.symmetric(
    horizontal: context.spacing.space3,
    vertical: context.spacing.space1,
  );

  /// How wide the bar has to be to show [choices] without cutting a label.
  static double widthFor(
    BuildContext context,
    Iterable<Choice<Object?>> choices,
  ) {
    final style = Theme.of(context).textTheme.labelMedium;
    var widest = 0.0;
    for (final choice in choices) {
      final words = TextPainter(
        text: TextSpan(text: choice.label, style: style),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 1,
      )..layout();
      widest = max(widest, words.width + (choice.icon == null ? 0 : 24));
      words.dispose();
    }
    return (widest + _paddingOf(context).horizontal + 1) * choices.length +
        _edge * 2;
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final hovered = useState(false);
    final focused = useState(false);
    final holdsKeyboard = useState(false);
    final down = useState(false);
    final over = useState<int?>(null);
    final dragged = useState<int?>(null);
    final own = choices.indexWhere((choice) => choice.value == selected);
    final index = dragged.value ?? own;
    final reach = useSpringTo(
      enabled && (hovered.value || focused.value) ? 1 : 0,
      still: still,
      // Sinking settles without a bounce, which would read as rising.
      stiffness: 600,
      damping: 49,
    );
    final press = useSpringTo(enabled && down.value ? 1 : 0, still: still);
    final place = useSpringTo(
      max(0, index).toDouble(),
      still: still,
      stiffness: 800,
      damping: 54,
    );
    final shown = useSpringTo(
      index < 0 ? 0 : 1,
      still: still,
      stiffness: 1200,
      damping: 60,
    );

    void pick(int next) {
      final choice = choices.elementAtOrNull(next);
      if (!enabled || choice == null || !choice.enabled) return;
      if (choice.value != selected) onSelected(choice.value);
    }

    void step(int by) {
      if (own < 0) {
        pick(choices.indexWhere((choice) => choice.enabled));
        return;
      }
      for (
        var next = own + by;
        next >= 0 && next < choices.length;
        next += by
      ) {
        if (choices[next].enabled) return pick(next);
      }
    }

    int at(Offset position) =>
        (position.dx / context.size!.width * choices.length).floor().clamp(
          0,
          choices.length - 1,
        );

    KeyEventResult key(FocusNode node, KeyEvent event) {
      if (!enabled || event is KeyUpEvent) return KeyEventResult.ignored;
      final leftToRight = Directionality.of(context) == TextDirection.ltr;
      switch (FieldCommands.changeValue.readIn(context, event)?.argument) {
        case TraversalDirection.right:
          step(leftToRight ? 1 : -1);
        case TraversalDirection.left:
          step(leftToRight ? -1 : 1);
        default:
          if (FieldCommands.first.read(event) != null) {
            pick(choices.indexWhere((choice) => choice.enabled));
          } else if (FieldCommands.last.read(event) != null) {
            pick(choices.lastIndexWhere((choice) => choice.enabled));
          } else {
            return KeyEventResult.ignored;
          }
      }
      return KeyEventResult.handled;
    }

    final colors = context.colors;
    final corners =
        radius ?? const BorderRadius.all(Radius.circular(Well.radius));
    final well = WellColors.of(context, fill: fill);
    final piece = context.isDarkMode
        ? Color.alphaBlend(
            colors.contentPrimary.withValues(alpha: 0.17),
            Surface.colorOf(context),
          )
        : Colors.white;

    // A choice with a color of its own gives it to the piece.
    Color pieceOf(int position) =>
        switch (choices.elementAtOrNull(position)?.color) {
          null => piece,
          final own => Color.alphaBlend(
            own.withValues(alpha: context.isDarkMode ? 0.34 : 0.2),
            context.isDarkMode ? Surface.colorOf(context) : piece,
          ),
        };

    final motion = Listenable.merge([
      reach.controller,
      press.controller,
      place.controller,
      shown.controller,
    ]);

    // The spring may pass the first and the last choice by a hair.
    double placed() =>
        clampDouble(place.value, 0, max(0, choices.length - 1).toDouble());

    Widget segment(int position) {
      final choice = choices[position];
      final picked = position == index;
      final available = enabled && choice.enabled;
      final quiet = !choice.enabled
          ? colors.contentDisabled
          : over.value == position && available
          ? colors.contentPrimary
          : colors.contentSecondary;
      final ownColor = choice.color;
      final onPiece = !choice.enabled
          ? colors.contentDisabled
          : ownColor == null
          ? colors.contentPrimary
          : ownColor.readableOn(
              pieceOf(position),
              contrast: identityTextContrast,
            );
      Widget face = Padding(
        padding: padding ?? _paddingOf(context),
        child: ListenableBuilder(
          listenable: motion,
          // The ink changes as the piece slides under it.
          builder: (context, child) {
            final ink = Color.lerp(
              quiet,
              onPiece,
              clampDouble(1 - (placed() - position).abs(), 0, 1) *
                  clampDouble(shown.value, 0, 1),
            )!;
            return DefaultTextStyle.merge(
              style: Theme.of(context).textTheme.labelMedium!
                  .copyWith(color: ink),
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              child: IconTheme.merge(
                data: IconThemeData(size: 18, color: ink),
                child: child!,
              ),
            );
          },
          child:
              choice.content ??
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                spacing: 6,
                children: [
                  ?choice.icon,
                  Flexible(child: Text(choice.label)),
                ],
              ),
        ),
      );
      if (choice.note case final note?) {
        face = Tooltip(message: note, child: face);
      }
      return Expanded(
        child: MouseRegion(
          onEnter: (_) => over.value = position,
          onExit: (_) {
            if (over.value == position) over.value = null;
          },
          cursor: available && !picked
              ? SystemMouseCursors.click
              : SystemMouseCursors.basic,
          child: MergeSemantics(
            child: Semantics(
              button: true,
              inMutuallyExclusiveGroup: true,
              selected: picked,
              enabled: available,
              // The bar is one stop, so one choice says where the keyboard is.
              focusable: position == max(0, own) ? true : null,
              focused: position == max(0, own) ? holdsKeyboard.value : null,
              onTap: available ? () => pick(position) : null,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                excludeFromSemantics: true,
                onTap: available ? () => pick(position) : null,
                child: Center(child: face),
              ),
            ),
          ),
        ),
      );
    }

    final bar = ListenableBuilder(
      listenable: motion,
      builder: (context, child) => CustomPaint(
        painter: _ChoiceBarPainter(
          count: choices.length,
          place: place.value,
          shown: shown.value,
          touch: ControlTouch(
            reach: reach.value,
            press: press.value,
            ring: focused.value,
          ),
          corners: corners,
          reversed: Directionality.of(context) == TextDirection.rtl,
          well: well,
          piece: Color.lerp(
            pieceOf(placed().floor()),
            pieceOf(placed().ceil()),
            placed() - placed().floor(),
          )!,
          ring: colors.focusRing,
        ),
        child: child,
      ),
      child: IntrinsicWidth(
        child: SizedBox(
          height: MediaQuery.textScalerOf(context).scale(controlHeight),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: _edge),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var position = 0; position < choices.length; position++)
                  segment(position),
              ],
            ),
          ),
        ),
      ),
    );

    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: semanticLabel,
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        includeSemantics: false,
        onKeyEvent: key,
        child: FocusableActionDetector(
          enabled: enabled,
          focusNode: focusNode,
          includeFocusSemantics: false,
          onShowHoverHighlight: (on) => hovered.value = on,
          onShowFocusHighlight: (on) => focused.value = on,
          onFocusChange: (on) => holdsKeyboard.value = on,
          child: Listener(
            onPointerDown: (_) => down.value = true,
            onPointerUp: (_) => down.value = false,
            onPointerCancel: (_) => down.value = false,
            child: GestureDetector(
              excludeFromSemantics: true,
              onHorizontalDragUpdate: !enabled
                  ? null
                  : (details) {
                      final next = at(details.localPosition);
                      if (choices[next].enabled) dragged.value = next;
                    },
              onHorizontalDragEnd: (_) {
                final next = dragged.value;
                dragged.value = null;
                if (next != null) pick(next);
              },
              onHorizontalDragCancel: () => dragged.value = null,
              child: Opacity(opacity: enabled ? 1 : 0.38, child: bar),
            ),
          ),
        ),
      ),
    );
  }
}

final class _ChoiceBarPainter extends CustomPainter {
  const _ChoiceBarPainter({
    required this.count,
    required this.place,
    required this.shown,
    required this.touch,
    required this.corners,
    required this.reversed,
    required this.well,
    required this.piece,
    required this.ring,
  });

  final int count;
  final double place;
  final double shown;
  final ControlTouch touch;
  final BorderRadius corners;
  final bool reversed;
  final WellColors well;
  final Color piece;
  final Color ring;

  @override
  void paint(Canvas canvas, Size size) {
    final shape = corners.toRRect(Offset.zero & size);
    paintWell(canvas, shape, colors: well, sunk: touch.reach);
    if (shown > 0 && count > 0) {
      const edge = ChoiceBar._edge;
      final width = (size.width - edge * 2) / count;
      final from = reversed ? count - 1 - place : place;
      final rect = Rect.fromLTWH(
        edge + width * from,
        edge,
        width,
        size.height - edge * 2,
      );
      paintPiece(
        canvas,
        RRect.fromRectAndCorners(
          Rect.fromCenter(
            // It stays where it is while its side shows below it, so its label
            // never moves. Text that moves less than a pixel jitters.
            center:
                rect.center +
                Offset(0, 1.5 * touch.popped * clampDouble(shown, 0, 1)),
            width: rect.width * (0.8 + 0.2 * shown) - 3 * touch.press,
            height: rect.height * (0.8 + 0.2 * shown) - 1 * touch.press,
          ),
          topLeft: _inner(corners.topLeft),
          topRight: _inner(corners.topRight),
          bottomLeft: _inner(corners.bottomLeft),
          bottomRight: _inner(corners.bottomRight),
        ),
        color: piece.withValues(alpha: piece.a * clampDouble(shown, 0, 1)),
        popped: touch.popped * clampDouble(shown, 0, 1),
      );
    }
    if (touch.ring) paintRing(canvas, shape, ring, gap: 3);
  }

  /// Runs along the corner of the bar at the same distance.
  static Radius _inner(Radius corner) =>
      Radius.circular(max(2, corner.x - ChoiceBar._edge));

  @override
  bool shouldRepaint(_ChoiceBarPainter old) => true;
}

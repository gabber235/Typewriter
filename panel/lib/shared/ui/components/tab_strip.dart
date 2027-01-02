import "package:typewriter_panel/typewriter_panel.dart";

/// One page a [TabStrip] leads to.
@immutable
final class TabEntry {
  const TabEntry({
    required this.id,
    required this.label,
    this.icon,
    this.problems = 0,
    this.severe = false,
  });

  final String id;
  final String label;
  final Widget? icon;

  /// How much is wrong on that page. Without anything wrong it shows nothing.
  final int problems;
  final bool severe;
}

/// The tabs of the page right below. The one that is open runs into that page,
/// and slides over when another opens.
///
/// It is one stop for the keyboard, and the arrow keys left and right open the
/// tab beside it.
class TabStrip extends HookWidget {
  const TabStrip({
    required this.tabs,
    required this.selected,
    required this.onSelected,
    this.page,
    super.key,
  });

  final List<TabEntry> tabs;
  final String selected;

  /// Null while the page cannot change.
  final ValueChanged<String>? onSelected;

  /// The color of the page below, if that is not what the strip stands on.
  final Color? page;

  static const _radius = Radius.circular(10);

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final index = max(0, tabs.indexWhere((tab) => tab.id == selected));
    final over = useState<int?>(null);
    final focused = useState(false);
    final holdsKeyboard = useState(false);
    final keys = useMemoized(() => [for (final _ in tabs) GlobalKey()], [
      tabs.length,
    ]);
    final strip = useMemoized(GlobalKey.new);
    final place = useSpringTo(
      index.toDouble(),
      still: still,
      stiffness: 700,
      damping: 50,
    );
    final outside = OutsidePlate.themeOf(context);
    final plated = OutsidePlate.isOnPlate(context);
    final page = this.page ?? Surface.colorOf(context);
    final colors = context.colors;

    useEffect(() {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final tab = keys.elementAtOrNull(index)?.currentContext;
        if (tab == null || !tab.mounted) return;
        glideToMiddle(tab);
      });
      return null;
    }, [index]);

    void open(int next) {
      final tab = tabs.elementAtOrNull(next);
      if (tab == null || next == index) return;
      onSelected?.call(tab.id);
    }

    KeyEventResult key(FocusNode node, KeyEvent event) {
      if (onSelected == null || event is KeyUpEvent) {
        return KeyEventResult.ignored;
      }
      final onward = Directionality.of(context) == TextDirection.ltr ? 1 : -1;
      switch (FieldCommands.changeValue.readIn(context, event)?.argument) {
        case TraversalDirection.right:
          open(index + onward);
        case TraversalDirection.left:
          open(index - onward);
        default:
          if (FieldCommands.first.read(event) != null) {
            open(0);
          } else if (FieldCommands.last.read(event) != null) {
            open(tabs.length - 1);
          } else {
            return KeyEventResult.ignored;
          }
      }
      return KeyEventResult.handled;
    }

    Widget tab(int at) {
      final entry = tabs[at];
      final open_ = at == index;
      final available = onSelected != null;
      final said = switch (entry.problems) {
        0 => null,
        1 => "1 problem",
        final many => "$many problems",
      };
      final quiet = over.value == at && available
          ? colors.contentPrimary
          : colors.contentSecondary;
      final onPage = plated
          ? outside.extension<TypewriterColors>()!.contentPrimary
          : colors.contentPrimary;
      return MouseRegion(
        key: keys[at],
        cursor: available && !open_
            ? SystemMouseCursors.click
            : SystemMouseCursors.basic,
        onEnter: (_) => over.value = at,
        onExit: (_) {
          if (over.value == at) over.value = null;
        },
        child: MergeSemantics(
          child: Semantics(
            role: SemanticsRole.tab,
            selected: open_,
            enabled: available,
            // The strip is one stop, so its open tab says where the keyboard is.
            focusable: open_ ? true : null,
            focused: open_ ? holdsKeyboard.value : null,
            value: said,
            onTap: available ? () => open(at) : null,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              excludeFromSemantics: true,
              onTap: available ? () => open(at) : null,
              child: ListenableBuilder(
                listenable: place.controller,
                builder: (context, child) {
                  // The ink changes as the open tab slides under it.
                  final ink = Color.lerp(
                    quiet,
                    onPage,
                    clampDouble(1 - (place.value - at).abs(), 0, 1),
                  )!;
                  return DefaultTextStyle.merge(
                    style: context.theme.textTheme.labelLarge?.copyWith(
                      color: ink,
                    ),
                    maxLines: 1,
                    child: IconTheme.merge(
                      data: IconThemeData(size: 16, color: ink),
                      child: child!,
                    ),
                  );
                },
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: context.spacing.space3,
                    vertical: context.spacing.space2,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 6,
                    children: [
                      ?entry.icon,
                      // The sign stands in the room beside the name, so the
                      // tabs stay where they are when a problem comes or goes.
                      Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Text(entry.label),
                          if (said != null)
                            PositionedDirectional(
                              end: -12,
                              top: -4,
                              child: Tooltip(
                                message: said,
                                excludeFromSemantics: true,
                                child: ProblemSign(
                                  severe: entry.severe,
                                  size: 12,
                                  on: open_ ? page : Surface.colorOf(context),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    Rect? rectOf(int at) {
      final box = keys.elementAtOrNull(at)?.currentContext?.findRenderObject();
      final around = strip.currentContext?.findRenderObject();
      if (box is! RenderBox || around is! RenderBox || !box.hasSize) {
        return null;
      }
      return box.localToGlobal(Offset.zero, ancestor: around) & box.size;
    }

    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      includeSemantics: false,
      onKeyEvent: key,
      child: FocusableActionDetector(
        enabled: onSelected != null,
        includeFocusSemantics: false,
        onShowFocusHighlight: (on) => focused.value = on,
        onFocusChange: (on) => holdsKeyboard.value = on,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: plated ? null : WellColors.of(context).fill,
            borderRadius: const BorderRadius.vertical(top: _radius),
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Padding(
              padding: EdgeInsets.only(
                top: plated ? 0 : context.spacing.space1,
              ),
              child: CustomPaint(
                key: strip,
                painter: _OpenTabPainter(
                  place: place.controller,
                  at: () => place.value,
                  rectOf: rectOf,
                  count: tabs.length,
                  page: page,
                  hover: over.value == index ? null : over.value,
                  hoverColor: colors.contentPrimary.withValues(alpha: 0.12),
                  hoverRadius: context.shapes.mediumRadius,
                  ring: focused.value ? colors.focusRing : null,
                ),
                child: Semantics(
                  role: SemanticsRole.tabBar,
                  container: true,
                  explicitChildNodes: true,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var at = 0; at < tabs.length; at++) tab(at),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _OpenTabPainter extends CustomPainter {
  _OpenTabPainter({
    required Listenable place,
    required this.at,
    required this.rectOf,
    required this.count,
    required this.page,
    required this.hover,
    required this.hoverColor,
    required this.hoverRadius,
    required this.ring,
  }) : super(repaint: place);

  final double Function() at;
  final Rect? Function(int index) rectOf;
  final int count;
  final Color page;
  final int? hover;
  final Color hoverColor;
  final Radius hoverRadius;
  final Color? ring;

  @override
  void paint(Canvas canvas, Size size) {
    if (count == 0) return;
    if (hover case final hover?) {
      if (rectOf(hover) case final rect?) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(rect.deflate(3), hoverRadius),
          Paint()..color = hoverColor,
        );
      }
    }
    // The spring may pass the first and the last tab by a hair.
    final place = clampDouble(at(), 0, (count - 1).toDouble());
    final from = rectOf(place.floor());
    final to = rectOf(place.ceil());
    if (from == null || to == null) return;
    final tab = Rect.lerp(from, to, place - place.floor())!;
    const corner = 10.0;
    const foot = 7.0;
    final shape = Path()
      ..moveTo(tab.left - foot, tab.bottom)
      ..arcToPoint(
        Offset(tab.left, tab.bottom - foot),
        radius: const Radius.circular(foot),
        clockwise: false,
      )
      ..lineTo(tab.left, tab.top + corner)
      ..arcToPoint(
        Offset(tab.left + corner, tab.top),
        radius: const Radius.circular(corner),
      )
      ..lineTo(tab.right - corner, tab.top)
      ..arcToPoint(
        Offset(tab.right, tab.top + corner),
        radius: const Radius.circular(corner),
      )
      ..lineTo(tab.right, tab.bottom - foot)
      ..arcToPoint(
        Offset(tab.right + foot, tab.bottom),
        radius: const Radius.circular(foot),
        clockwise: false,
      )
      ..close();
    canvas.drawPath(shape, Paint()..color = page);
    if (ring case final ring?) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(tab.deflate(4), const Radius.circular(7)),
        Paint()
          ..color = ring
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }
  }

  @override
  bool shouldRepaint(_OpenTabPainter oldDelegate) => true;
}

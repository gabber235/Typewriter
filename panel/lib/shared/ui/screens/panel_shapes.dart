import "package:typewriter_panel/typewriter_panel.dart";

/// A made up panel: its bar, its sidebar and an open page. It is only read for
/// its shapes, while nothing of the real one is known.
class PanelSample extends StatelessWidget {
  const PanelSample({super.key});

  @override
  Widget build(BuildContext context) {
    final space = context.spacing;
    final wide = !context.isMobile;
    return ColoredBox(
      color: context.colors.ground,
      child: Column(
        children: [
          SizedBox(
            height: 56,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: space.space5),
              child: Row(
                spacing: space.space4,
                children: [
                  const _Named(MaterialSymbols.dns, "Riverside"),
                  if (wide) const Text("Main realm"),
                ],
              ),
            ),
          ),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (wide)
                  const SizedBox(
                    width: 248,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _Link("Library"),
                        _Link("Tags"),
                        _Group("Organization"),
                        _Link("Services"),
                        _Link("Members"),
                        _Link("Join requests"),
                        _Link("Join codes"),
                        Spacer(),
                        _Link("Somebody online"),
                        _Link("Your account"),
                      ],
                    ),
                  ),
                Expanded(
                  child: Padding(
                    padding: EdgeInsetsDirectional.only(
                      end: wide ? space.space2 : 0,
                      bottom: wide ? space.space2 : 0,
                    ),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: context.colors.canvas,
                        borderRadius: context.shapes.largeBorderRadius,
                      ),
                      child: const ResourceSample(),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A made up open resource: its heading, and its workspace of cards.
class ResourceSample extends StatelessWidget {
  const ResourceSample({super.key});

  static const _cards = [
    ("Meet the ferryman", "Dialogue"),
    ("Cross the river", "Quest"),
    ("Bridge is out", "Fact"),
    ("Pay the toll", "Action"),
    ("Night watch", "Event"),
    ("Old map", "Item"),
    ("Return home", "Quest"),
    ("Storm warning", "Sound"),
  ];

  static const _card = 156.0;

  /// About how high the heading above the cards is.
  static const _heading = 100.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, place) {
      final space = context.spacing;
      final across =
          (place.maxWidth - 2 * space.space4 + space.space6) ~/
          (_card + space.space6);
      final down = ((place.maxHeight - _heading) / (_card + space.space6))
          .ceil();
      return _Cut(
        padding: EdgeInsets.all(space.space4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: space.space6,
          children: [
            const PageHeading(
              title: "The river",
              subtext: "Everything that happens at the crossing.",
            ),
            Wrap(
              spacing: space.space6,
              runSpacing: space.space6,
              children: [
                for (var i = 0; i < max(1, across) * max(1, down); i++)
                  if (_cards[i % _cards.length] case (final title, final kind))
                    GridSelectableCard(
                      title: title,
                      badgeLabel: kind,
                      baseColor: context.colors.brand,
                      isSelected: false,
                      isFocused: false,
                      isHovered: false,
                      header: const Icon(Icons.memory_outlined, size: 30),
                      width: _card,
                      height: _card,
                    ),
              ],
            ),
          ],
        ),
      );
    },
  );
}

/// Shows as much of [child] as fits.
class _Cut extends StatelessWidget {
  const _Cut({required this.padding, required this.child});

  final EdgeInsets padding;
  final Widget child;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    primary: false,
    physics: const NeverScrollableScrollPhysics(),
    padding: padding,
    child: child,
  );
}

class _Named extends StatelessWidget {
  const _Named(this.icon, this.name);

  final String icon;
  final String name;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    spacing: context.spacing.space2,
    children: [
      Icones(icon, size: 18),
      Text(name, style: Theme.of(context).textTheme.labelMedium),
    ],
  );
}

class _Group extends StatelessWidget {
  const _Group(this.name);

  final String name;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      context.spacing.space3,
      context.spacing.space5,
      context.spacing.space3,
      context.spacing.space2,
    ),
    child: Text(name, style: Theme.of(context).textTheme.labelMedium),
  );
}

class _Link extends StatelessWidget {
  const _Link(this.name);

  final String name;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      context.spacing.space3,
      context.spacing.space2,
      context.spacing.space3,
      context.spacing.space2,
    ),
    child: Row(
      spacing: context.spacing.space3,
      children: [
        const Icones(MaterialSymbols.dns, size: 20),
        Flexible(
          child: Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.labelLarge,
          ),
        ),
      ],
    ),
  );
}

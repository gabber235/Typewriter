import "package:typewriter_panel/typewriter_panel.dart";

/// A made up panel: its bar, its sidebar and an open page. It is only read for
/// its shapes, while nothing of the real one is known.
class PanelSample extends ConsumerWidget {
  const PanelSample({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final space = context.spacing;
    final wide = !context.isMobile;
    final controls = ref.watch(windowBarProvider);
    return ColoredBox(
      color: context.colors.ground,
      child: Column(
        children: [
          SizedBox(
            height: controls == null ? 56 : WindowBar.height,
            child: Padding(
              padding: EdgeInsets.only(
                left: (controls?.leftRoom ?? 0) + space.space5,
                right: (controls?.rightRoom ?? 0) + space.space5,
              ),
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
                        _Link("People"),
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

/// A made up open resource: the bar that tells where it is, and its workspace
/// of cards.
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

  /// The size of a book in the library, where most visits start, and the room
  /// around it.
  static const _card = Size(175, 250);
  static const _room = Size(219, 304);

  static const _bar = 44.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, place) {
      final side = place.maxWidth < 2 * _room.width ? 14.0 : 38.0;
      final across = max(1, (place.maxWidth - side) ~/ _room.width);
      final down = max(1, ((place.maxHeight - _bar) / _room.height).ceil());
      return _Cut(
        padding: EdgeInsets.symmetric(horizontal: side),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(
              height: _bar,
              child: _Named(MaterialSymbols.dns, "The river"),
            ),
            SizedBox(height: context.spacing.space5),
            Wrap(
              spacing: _room.width - _card.width,
              runSpacing: _room.height - _card.height,
              children: [
                for (var i = 0; i < across * down; i++)
                  if (_cards[i % _cards.length] case (final title, final kind))
                    GridSelectableCard(
                      title: title,
                      badgeLabel: kind,
                      baseColor: context.colors.brand,
                      isSelected: false,
                      isFocused: false,
                      isHovered: false,
                      header: const Icon(Icons.memory_outlined, size: 30),
                      width: _card.width,
                      height: _card.height,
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

import "package:typewriter_panel/typewriter_panel.dart";

/// A made up panel: its bar, its sidebar and an open page. It is only read for
/// its shapes, while nothing of the real one is known.
class PanelSample extends StatelessWidget {
  const PanelSample({super.key});

  @override
  Widget build(BuildContext context) {
    final space = context.spacing;
    final wide = !context.isMobile;
    return Column(
      children: [
        SizedBox(
          height: 50,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: space.space3),
            child: Row(
              spacing: space.space2,
              children: [
                const _Named(MaterialSymbols.dns, "Riverside"),
                if (wide) const _Named(MaterialSymbols.key, "Main realm"),
                const Spacer(),
                Button.icon(
                  label: "Activity",
                  icon: const Icones(MaterialSymbols.dns),
                  onPressed: () {},
                ),
                Button.icon(
                  label: "Menu",
                  icon: const Icones(MaterialSymbols.dns),
                  onPressed: () {},
                ),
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
                  width: 220,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _Group("Realm"),
                      _Link("Pages"),
                      _Link("Shared configurations"),
                      _Link("Layouts"),
                      _Group("Organization"),
                      _Link("Services"),
                      _Link("Members"),
                      _Link("Join requests"),
                      _Link("Join codes"),
                      Spacer(),
                      _Link("Support"),
                      _Link("Documentation"),
                    ],
                  ),
                ),
              Expanded(
                child: Padding(
                  padding: EdgeInsets.all(space.space2),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.surface,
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
    );
  }
}

/// A made up open resource: its heading, what it belongs with, and its
/// workspace of cards.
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

  @override
  Widget build(BuildContext context) {
    final space = context.spacing;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!context.isMobile)
          Padding(
            padding: EdgeInsets.symmetric(vertical: space.space4),
            child: const SizedBox(
              width: 200,
              child: Column(
                children: [
                  _Link("Chapter one"),
                  _Link("The river", depth: 1),
                  _Link("Old bridge", depth: 1),
                  _Link("Chapter two"),
                  _Link("Harbor", depth: 1),
                  _Link("Epilogue"),
                ],
              ),
            ),
          ),
        Expanded(
          child: SingleChildScrollView(
            primary: false,
            physics: const NeverScrollableScrollPhysics(),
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
                    for (final (title, kind) in _cards)
                      GridSelectableCard(
                        title: title,
                        badgeLabel: kind,
                        baseColor: context.colors.brand,
                        isSelected: false,
                        isFocused: false,
                        isHovered: false,
                        header: const Icon(Icons.memory_outlined, size: 30),
                        width: 156,
                        height: 156,
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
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
  const _Link(this.name, {this.depth = 0});

  final String name;
  final int depth;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      context.spacing.space3 + depth * context.spacing.space5,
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

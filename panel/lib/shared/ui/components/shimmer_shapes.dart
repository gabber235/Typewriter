import "package:typewriter_panel/typewriter_panel.dart";

bool _narrow(BuildContext context) => MediaQuery.sizeOf(context).width < 600;

/// The row most lists have: a picture or box to tick, two lines about it, and
/// what stands at its end.
class ShimmerListRow extends StatelessWidget {
  const ShimmerListRow({
    this.leading = const ShimmerBox.circle(36),
    this.trailing = const [],
    super.key,
  });

  final Widget leading;
  final List<Widget> trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.symmetric(
      horizontal: context.spacing.space2,
      vertical: context.spacing.space3,
    ),
    child: Row(
      spacing: context.spacing.space3,
      children: [
        leading,
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _line(0.55, Theme.of(context).textTheme.labelLarge),
              _line(0.8, Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ),
        // A phone has no room for all of them.
        ...trailing.take(_narrow(context) ? 1 : trailing.length),
      ],
    ),
  );

  Widget _line(double share, TextStyle? style) => ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 280),
    child: FractionallySizedBox(
      widthFactor: share,
      child: ShimmerBox.line(style: style),
    ),
  );
}

/// A list that is on its way, for the slivers of a page.
class SliverShimmerList extends StatelessWidget {
  const SliverShimmerList({
    required this.label,
    this.row = const ShimmerListRow(),
    super.key,
  });

  /// What is loading, for a screen reader.
  final String label;
  final Widget row;

  @override
  Widget build(BuildContext context) => SliverSemantics(
    label: "Loading $label",
    container: true,
    sliver: SliverToBoxAdapter(child: ShimmerRows(row: row)),
  );
}

/// The cards of a graph or grid.
class ShimmerCards extends StatelessWidget {
  const ShimmerCards({this.count = 6, super.key});

  final int count;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.all(context.spacing.space6),
    child: Wrap(
      alignment: WrapAlignment.center,
      spacing: context.spacing.space6,
      runSpacing: context.spacing.space6,
      children: [
        for (var card = 0; card < count; card++)
          SizedBox(
            width: 176,
            height: 176,
            child: Stack(
              children: [
                Positioned.fill(
                  child: ShimmerBox(radius: context.shapes.large),
                ),
                Padding(
                  padding: EdgeInsets.all(context.spacing.space4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const ShimmerBox.circle(28),
                      const Spacer(),
                      ShimmerBox.line(
                        width: 110,
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      ShimmerBox.line(
                        width: 72,
                        style: Theme.of(context).textTheme.labelSmall,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    ),
  );
}

/// The panel itself: its sidebar, its bar and a page. Stands in for all of it
/// while nothing of it is known yet.
class ShimmerPanel extends StatelessWidget {
  const ShimmerPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final space = context.spacing;
    final page = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.symmetric(vertical: space.space2),
          child: Row(
            spacing: space.space3,
            children: [
              const ShimmerBox(width: 100, height: 30),
              const Spacer(),
              if (!_narrow(context)) const ShimmerBox(width: 160, height: 30),
              const ShimmerBox.circle(30),
            ],
          ),
        ),
        SizedBox(height: space.space6),
        ShimmerBox.line(
          width: 220,
          style: Theme.of(context).textTheme.headlineMedium,
        ),
        ShimmerBox.line(
          width: 320,
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        SizedBox(height: space.space6),
        const ShimmerRows(
          row: ShimmerListRow(trailing: [ShimmerBox(width: 72, height: 24)]),
        ),
      ],
    );
    return Padding(
      padding: EdgeInsets.all(space.space4),
      child: _narrow(context)
          ? page
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: space.space8,
              children: [
                SizedBox(
                  width: 180,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: space.space3,
                    children: [
                      const ShimmerBox(width: 180, height: 40),
                      SizedBox(height: space.space2),
                      for (final width in const [120.0, 96.0, 140.0, 84.0])
                        Row(
                          spacing: space.space3,
                          children: [
                            const ShimmerBox(width: 22, height: 22),
                            ShimmerBox.line(
                              width: width,
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
                Expanded(child: page),
              ],
            ),
    );
  }
}

import "package:typewriter_panel/typewriter_panel.dart";

/// What assistive technology reads while a command runs on a result.
const searchResultWorkingSemanticLabel = "Working";

/// Shows the icon or loading state that identifies a search result.
///
/// [icon] is supplied by the result renderer, while [loading] replaces the icon
/// without changing row identity. The surrounding result sets the palette.
class SearchResultIconTile extends StatelessWidget {
  const SearchResultIconTile({
    required this.icon,
    this.loading = false,
    super.key,
  });

  final Widget icon;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final SearchResultScope(:palette, :density) = SearchResultScope.of(context);
    return AnimatedContainer(
      duration: 180.ms,
      width: density.tileSize,
      height: density.tileSize,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: palette.tile,
        borderRadius: BorderRadius.circular(density.tileRadius),
      ),
      child: ElasticSwitcher(
        child: loading
            ? SizedBox.square(
                dimension: density.iconSize,
                child: CircularProgressIndicator(
                  semanticsLabel: searchResultWorkingSemanticLabel,
                  strokeWidth: 2,
                  color: palette.glyph,
                ),
              )
            : IconTheme.merge(
                data: IconThemeData(
                  color: palette.glyph,
                  size: density.iconSize,
                ),
                child: icon,
              ),
      ),
    );
  }
}

TextStyle _titleStyle(BuildContext context) {
  final SearchResultScope(:palette, :density) = SearchResultScope.of(context);
  return Theme.of(context).textTheme.labelLarge!.copyWith(
    color: palette.ink,
    fontSize: density.titleSize,
    fontVariations: const [FontVariation.weight(600)],
    height: 1.26,
  );
}

TextStyle _detailStyle(BuildContext context) {
  final SearchResultScope(:palette, :density) = SearchResultScope.of(context);
  return Theme.of(context).textTheme.bodySmall!.copyWith(
    color: palette.secondary,
    fontSize: density.detailSize,
    height: 1.22,
  );
}

/// The text of a search result: its [name], and below that what kind of result
/// it is, followed by its [details].
///
/// Plain text in [name] and [details] takes the style of its place. Portable
/// content keeps the styles it declares.
class SearchResultSummary extends StatelessWidget {
  const SearchResultSummary({
    required this.name,
    this.kindLabel = "",
    this.details = const [],
    super.key,
  });

  final Widget name;
  final String kindLabel;
  final List<Widget> details;

  @override
  Widget build(BuildContext context) {
    final SearchResultScope(:palette, :density) = SearchResultScope.of(context);
    final described = details.isEmpty
        ? null
        : Surface(
            color: palette.secondary.withValues(alpha: 0),
            foreground: palette.secondary,
            secondaryForeground: palette.secondary,
            child: DefaultTextStyle.merge(
              style: _detailStyle(context),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: context.spacing.space1,
                children: details,
              ),
            ),
          );
    final kind = kindLabel.isEmpty
        ? null
        : SearchResultTypeLabel(label: kindLabel);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: density.lineGap,
      children: [
        DefaultTextStyle.merge(style: _titleStyle(context), child: name),
        if (kind != null && described != null)
          _KindAndDetails(kind: kind, details: described)
        else
          ?kind ?? described,
      ],
    );
  }
}

/// Puts [kind] before the first line of [details], with a dot between them, or
/// above them where one line has too little room for both.
class _KindAndDetails extends StatelessWidget {
  const _KindAndDetails({required this.kind, required this.details});

  final Widget kind;
  final Widget details;

  @override
  Widget build(BuildContext context) {
    final SearchResultScope(:palette, :density) = SearchResultScope.of(context);
    final roomForBoth =
        MediaQuery.textScalerOf(context).scale(density.detailSize) * 12;
    return LayoutBuilder(
      builder: (context, constraints) => constraints.maxWidth < roomForBoth
          ? Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: density.lineGap,
              children: [kind, details],
            )
          : Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                // A long kind, such as a type name, leaves half the line to the
                // details.
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: constraints.maxWidth / 2,
                  ),
                  child: kind,
                ),
                Flexible(
                  child: _AfterDot(
                    color: palette.secondary.withValues(alpha: 0.75),
                    textDirection: Directionality.of(context),
                    child: details,
                  ),
                ),
              ],
            ),
    );
  }
}

/// Puts a dot before [child], on its first line.
///
/// Details may turn out empty only once they are laid out, such as a list of
/// parents without any. Then there is no dot either.
class _AfterDot extends SingleChildRenderObjectWidget {
  const _AfterDot({
    required this.color,
    required this.textDirection,
    required Widget super.child,
  });

  final Color color;
  final TextDirection textDirection;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderAfterDot(color, textDirection);

  @override
  void updateRenderObject(BuildContext context, _RenderAfterDot renderObject) =>
      renderObject
        ..color = color
        ..textDirection = textDirection;
}

class _RenderAfterDot extends RenderShiftedBox {
  _RenderAfterDot(this._color, this._textDirection) : super(null);

  static const _radius = 1.5;

  /// The dot with the space on both sides of it.
  static const _lead = 17.0;

  /// How far the middle of lowercase letters lies above the baseline.
  static const _rise = 3.5;

  Offset? _dot;

  Color get color => _color;
  Color _color;
  set color(Color value) {
    if (_color == value) return;
    _color = value;
    markNeedsPaint();
  }

  TextDirection get textDirection => _textDirection;
  TextDirection _textDirection;
  set textDirection(TextDirection value) {
    if (_textDirection == value) return;
    _textDirection = value;
    markNeedsLayout();
  }

  BoxConstraints _inner(BoxConstraints constraints) =>
      constraints.loosen().deflate(const EdgeInsets.only(left: _lead));

  Size _outer(Size content, BoxConstraints constraints) =>
      constraints.constrain(
        content.isEmpty ? Size.zero : content + const Offset(_lead, 0),
      );

  @override
  double computeMinIntrinsicWidth(double height) =>
      _lead + super.computeMinIntrinsicWidth(height);

  @override
  double computeMaxIntrinsicWidth(double height) =>
      _lead + super.computeMaxIntrinsicWidth(height);

  @override
  double computeMinIntrinsicHeight(double width) =>
      super.computeMinIntrinsicHeight(max(0, width - _lead));

  @override
  double computeMaxIntrinsicHeight(double width) =>
      super.computeMaxIntrinsicHeight(max(0, width - _lead));

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      _outer(child!.getDryLayout(_inner(constraints)), constraints);

  @override
  double? computeDryBaseline(
    BoxConstraints constraints,
    TextBaseline baseline,
  ) => child!.getDryBaseline(_inner(constraints), baseline);

  @override
  void performLayout() {
    final child = this.child!
      ..layout(_inner(constraints), parentUsesSize: true);
    size = _outer(child.size, constraints);
    final leftToRight = _textDirection == TextDirection.ltr;
    (child.parentData! as BoxParentData).offset = Offset(
      leftToRight && !child.size.isEmpty ? _lead : 0,
      0,
    );
    final baseline =
        child.getDistanceToBaseline(TextBaseline.alphabetic) ??
        child.size.height;
    _dot = child.size.isEmpty
        ? null
        : Offset(
            leftToRight ? _lead / 2 : size.width - _lead / 2,
            baseline - _rise,
          );
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_dot case final dot?) {
      context.canvas.drawCircle(offset + dot, _radius, Paint()..color = _color);
    }
    super.paint(context, offset);
  }
}

/// Displays the primary result label, truncating it to one line.
///
/// Deprecated definitions remain discoverable but receive a wavy strike through. The widget
/// does not decide whether a result is deprecated; its caller maps domain metadata to [deprecated].
class SearchResultTitle extends StatelessWidget {
  const SearchResultTitle({
    required this.title,
    this.deprecated = false,
    super.key,
  });

  final String title;
  final bool deprecated;

  @override
  Widget build(BuildContext context) {
    return Text(
      title,
      style: _titleStyle(context).copyWith(
        decoration: deprecated ? TextDecoration.lineThrough : null,
        decorationThickness: 2.8,
        decorationColor: Theme.of(context).colorScheme.surface,
        decorationStyle: TextDecorationStyle.wavy,
      ),
      overflow: TextOverflow.ellipsis,
      maxLines: 1,
    );
  }
}

class SearchResultDescription extends StatelessWidget {
  const SearchResultDescription({required this.description, super.key});

  final String description;

  @override
  Widget build(BuildContext context) {
    return Text(
      description,
      style: _detailStyle(context),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}

/// Names the kind of a search result in the accent of the result.
class SearchResultTypeLabel extends StatelessWidget {
  const SearchResultTypeLabel({required this.label, super.key});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Text(
      // Only the first letter changes, so an acronym in a type name survives.
      "${label.characters.take(1).toUpperCase()}${label.characters.skip(1)}",
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.labelSmall?.copyWith(
        color: SearchResultScope.of(context).palette.kind,
        fontVariations: const [FontVariation.weight(550)],
      ),
    );
  }
}

/// Hints at the keyboard shortcut that opens a search result.
///
/// Shortcut registration belongs to [SearchShortcuts].
class SearchResultShortcut extends StatelessWidget {
  const SearchResultShortcut({required this.activator, super.key});

  final ShortcutActivator activator;

  @override
  Widget build(BuildContext context) {
    final color = SearchResultScope.of(context).palette.secondary;
    return ShortcutDisplay(
      shortcut: activator,
      style: KeyStyle.outline(
        foregroundColor: color,
        borderColor: color.withValues(alpha: 0.47),
      ),
    );
  }
}

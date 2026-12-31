import "package:typewriter_panel/typewriter_panel.dart";

/// What a resource is called, and under that one line about it.
///
/// Its words are as large as the [ResourceRoom] around it lets them be. A
/// [title] that does not fit takes more lines, then loses its middle, and tells
/// a person who points at the card the whole of it. The [detail] gets the whole
/// lines that are left.
class ResourceLabel extends StatefulWidget {
  const ResourceLabel({
    required this.title,
    this.named = true,
    this.detail,
    super.key,
  });

  final String title;

  /// Whether [title] is a name a person gave. Another one is softer.
  final bool named;

  /// Left out when it repeats the [title].
  final String? detail;

  @override
  State<ResourceLabel> createState() => _ResourceLabelState();
}

class _ResourceLabelState extends State<ResourceLabel> {
  CardTip? _tip;
  String? _told;

  String? get _detail => widget.detail == widget.title ? null : widget.detail;

  void _tell(String? name) {
    if (name == _told) return;
    _told = name;
    _tip?.tell(this, name);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final tip = CardTip.maybeOf(context);
    if (tip == _tip) return;
    _tip?.tell(this, null);
    _tip = tip;
    _told = null;
  }

  @override
  void dispose() {
    _tip?.tell(this, null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final room = ResourceRoom.maybeOf(context);
    final text = context.theme.textTheme;
    final scaler = MediaQuery.textScalerOf(context);
    final title = widget.title;
    final detail = _detail;
    if (room?.isNarrow ?? false) {
      _tell(title);
      return Semantics(label: [title, ?detail].join("\n"));
    }
    final ink = room?.ink ?? Surface.foregroundOf(context);
    final softInk = room?.softInk ?? Surface.secondaryForegroundOf(context);
    final titleStyle = text.bodyMedium!.copyWith(
      fontSize: room?.titleSize ?? 13,
      height: 1.25,
      fontVariations: [.weight(widget.named ? 650 : 400)],
      color: widget.named ? ink : softInk,
    );
    final detailStyle = text.bodySmall!.copyWith(
      fontSize: room?.detailSize ?? 12,
      height: 1.3,
      color: softInk,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final height = constraints.maxHeight;
        final titleLine = scaler.scale(titleStyle.fontSize!) * 1.25;
        final detailLine = scaler.scale(detailStyle.fontSize!) * 1.3;
        int fitting(double room, double line, int most) =>
            room.isFinite ? (room / line + 0.02).floor().clamp(0, most) : most;
        // Enlarged text keeps the name whole in height and leaves the rest out.
        final most = max(
          1,
          fitting(height, titleLine, room?.isTall ?? false ? 3 : 2),
        );
        var lines = 1;
        final name = title.shortened((shown) {
          final painter = TextPainter(
            text: TextSpan(text: shown, style: titleStyle),
            textDirection: Directionality.of(context),
            textScaler: scaler,
            maxLines: most,
          )..layout(maxWidth: constraints.maxWidth);
          final fits = !painter.didExceedMaxLines;
          lines = fits ? painter.computeLineMetrics().length : most;
          painter.dispose();
          return fits;
        });
        final rest = detail == null || (room?.isLow ?? false)
            ? 0
            : fitting(height - lines * titleLine, detailLine, 100);
        final whole = name == title;
        _tell(whole ? null : title);
        final words = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              name,
              maxLines: most,
              overflow: TextOverflow.ellipsis,
              // What has no room is still there to hear.
              semanticsLabel: whole && (detail == null || rest > 0)
                  ? null
                  : [title, if (rest == 0) ?detail].join("\n"),
              style: titleStyle,
            ),
            if (detail != null && rest > 0)
              Text(
                detail,
                maxLines: rest,
                overflow: TextOverflow.ellipsis,
                style: detailStyle,
              ),
          ],
        );
        return SizedBox(
          width: constraints.hasBoundedWidth ? constraints.maxWidth : null,
          child: titleLine <= height
              ? words
              // The name stays, however large the words are.
              : OverflowBox(
                  alignment: AlignmentDirectional.centerStart,
                  fit: OverflowBoxFit.deferToChild,
                  maxHeight: double.infinity,
                  child: words,
                ),
        );
      },
    );
  }
}

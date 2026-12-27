import "package:typewriter_panel/typewriter_panel.dart";

/// Builds selector contents and closes the owning popup through [onSelect].
typedef SelectorContentBuilder<T> = Widget Function(
  List<T> items,
  T? selected,
  void Function(T) onSelect,
);

/// What a selector shows of the choice it is on.
@immutable
final class SelectorFace {
  const SelectorFace({
    required this.label,
    required this.icon,
    this.empty = false,
  });

  final String label;
  final Widget icon;

  /// Whether [label] asks for a choice instead of naming one.
  final bool empty;
}

/// Says where a person is and lets them go somewhere else of the same kind.
///
/// It stands in the app bar, such as for the organization, the realm and every
/// resource on the way to the open one. It reads as a name until it is reached.
/// The choices open in a popup, or in a sheet on a phone. Loading and failure
/// stay visible instead of looking like an empty list.
class SelectorPopup<T> extends StatelessWidget {
  const SelectorPopup({
    required this.choices,
    required this.face,
    required this.contentBuilder,
    this.selected,
    this.name = "items",
    this.controller,
    super.key,
  });

  final AsyncValue<List<T>> choices;

  /// The current choice, or null when [face] knows it without.
  final AsyncValue<T?>? selected;
  final SelectorFace Function(T? selected) face;
  final SelectorContentBuilder<T> contentBuilder;
  final String name;

  /// Opens the popup from elsewhere, such as a shortcut.
  final AnchoredPopupController? controller;

  @override
  Widget build(BuildContext context) {
    final selected = this.selected;
    return selected == null
        ? _choices(null)
        : selected(
            name: name,
            builder: _choices,
            loading: (_) => _SelectorLoading(name: name),
            error: _SelectorFailure.new,
          );
  }

  Widget _choices(T? current) => choices(
    name: name,
    builder: (items) => _SelectorButton(
      face: face(current),
      controller: controller,
      content: (close) => contentBuilder(items, current, (_) => close()),
    ),
    loading: (_) => _SelectorLoading(name: name),
    error: _SelectorFailure.new,
  );
}

/// Placeholder shown while selector choices load. The shimmer has no text,
/// so assistive technology hears what is loading instead.
class _SelectorLoading extends StatelessWidget {
  const _SelectorLoading({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label: "Loading $name",
    child: ShimmerBox.rectangle(width: 120, height: _SelectorButton.height),
  );
}

class _SelectorFailure extends StatelessWidget {
  const _SelectorFailure(this.title, this.reason);

  final String title;
  final String reason;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: title,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 6,
      children: [
        Icones(
          MaterialSymbols.error_outline_rounded,
          size: 16,
          color: context.colors.contentDanger,
        ),
        Flexible(
          child: Text(
            reason,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: context.colors.contentDanger),
          ),
        ),
      ],
    ),
  );
}

class _SelectorButton extends StatelessWidget {
  const _SelectorButton({
    required this.face,
    required this.content,
    required this.controller,
  });

  static const height = 32.0;
  static const _widest = 220.0;

  /// Below this width only the icon fits.
  static const _iconOnly = 56.0;

  final SelectorFace face;
  final Widget Function(VoidCallback close) content;
  final AnchoredPopupController? controller;

  @override
  Widget build(BuildContext context) {
    if (context.isMobile) {
      return _trigger(
        context,
        () => showPanelSheet<void>(
          context: context,
          builder: (context) => content(Navigator.of(context).pop),
        ),
      );
    }
    return AnchoredPopup(
      controller: controller,
      offset: const Offset(0, 4),
      popupBuilder: (_, close) => content(close),
      builder: _trigger,
    );
  }

  Widget _trigger(BuildContext context, VoidCallback show) => LayoutBuilder(
    builder: (context, constraints) {
      final narrow = constraints.maxWidth < _iconOnly;
      final quiet = context.colors.contentSecondary;
      return Pressable(
        tooltip: narrow ? face.label : null,
        // A link to the same place, such as in the sidebar, has the bare name.
        label: face.empty ? face.label : "${face.label}, choose another",
        radius: 8,
        color: face.empty ? quiet : null,
        onPressed: show,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: height,
            maxWidth: _widest,
          ),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: narrow ? 6 : context.spacing.space2,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconTheme.merge(
                  data: const IconThemeData(size: 18),
                  child: face.icon,
                ),
                if (!narrow) ...[
                  SizedBox(width: context.spacing.space2),
                  Flexible(
                    child: Text(
                      face.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelMedium
                          ?.copyWith(color: face.empty ? quiet : null),
                    ),
                  ),
                  SizedBox(width: context.spacing.space1),
                  Icones(
                    MaterialSymbols.unfold_more_rounded,
                    size: 16,
                    color: quiet.withValues(alpha: 0.7),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    },
  );
}

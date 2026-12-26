import "package:typewriter_panel/typewriter_panel.dart";

/// Builds one item in a selector content surface.
typedef SelectorItemBuilder<T> = Widget Function(T item);

/// Builds selector contents and closes the owning popup through [onSelect].
typedef SelectorContentBuilder<T> = Widget Function(
  List<T> items,
  T? selected,
  void Function(T) onSelect,
);

/// Displays asynchronous choices in an anchored desktop popup or a mobile
/// bottom sheet. Loading and failure states stay visible at the selector
/// boundary instead of being interpreted as an empty choice list.
class SelectorPopup<T> extends ConsumerWidget {
  const SelectorPopup({
    required this.asyncValue,
    required this.buttonBuilder,
    required this.contentBuilder,
    this.name = "items",
    this.controller,
    super.key,
  });

  final AsyncValue<List<T>> asyncValue;
  final Widget Function(T? selected) buttonBuilder;
  final SelectorContentBuilder<T> contentBuilder;
  final String name;

  /// Opens the popup from elsewhere, such as a shortcut.
  final AnchoredPopupController? controller;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = asyncValue;

    return items(
      name: name,
      builder: (itemsList) {
        return _SelectorButton<T>(
          buttonBuilder: buttonBuilder,
          contentBuilder: contentBuilder,
          items: itemsList,
          selected: null,
          controller: controller,
        );
      },
      loading: (_) => _SelectorLoading(name: name),
      error: (title, error) => Text(error),
    );
  }
}

/// Selector variant that waits for both choices and the current selection
/// before opening the shared content surface.
class SelectorPopupWithSelection<T> extends ConsumerWidget {
  const SelectorPopupWithSelection({
    required this.itemsAsync,
    required this.selectedAsync,
    required this.buttonBuilder,
    required this.contentBuilder,
    this.name = "items",
    super.key,
  });

  final AsyncValue<List<T>> itemsAsync;
  final AsyncValue<T?> selectedAsync;
  final Widget Function(T? selected) buttonBuilder;
  final SelectorContentBuilder<T> contentBuilder;
  final String name;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return selectedAsync(
      name: name,
      builder: (selected) {
        return itemsAsync(
          name: name,
          builder: (items) {
            return _SelectorButton<T>(
              buttonBuilder: buttonBuilder,
              contentBuilder: contentBuilder,
              items: items,
              selected: selected,
            );
          },
          loading: (_) => _SelectorLoading(name: name),
          error: (title, error) => Text(error),
        );
      },
      loading: (_) => _SelectorLoading(name: name),
      error: (title, error) => Text(error),
    );
  }
}

/// Placeholder shown while selector choices load. The shimmer has no text,
/// so assistive technology hears what is loading instead.
class _SelectorLoading extends StatelessWidget {
  const _SelectorLoading({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      label: "Loading $name",
      child: ShimmerBox.rectangle(width: 200, height: 40),
    );
  }
}

class _SelectorButton<T> extends StatelessWidget {
  const _SelectorButton({
    required this.buttonBuilder,
    required this.contentBuilder,
    required this.items,
    required this.selected,
    this.controller,
    super.key,
  });

  final Widget Function(T? selected) buttonBuilder;
  final SelectorContentBuilder<T> contentBuilder;
  final List<T> items;
  final T? selected;
  final AnchoredPopupController? controller;

  @override
  Widget build(BuildContext context) {
    if (context.isMobile) {
      return _trigger(
        context,
        () => showPanelSheet<void>(
          context: context,
          builder: (context) => contentBuilder(
            items,
            selected,
            (_) => Navigator.of(context).pop(),
          ),
        ),
      );
    }
    return AnchoredPopup(
      controller: controller,
      offset: const Offset(0, 4),
      popupBuilder: (_, close) =>
          contentBuilder(items, selected, (_) => close()),
      builder: _trigger,
    );
  }

  Widget _trigger(BuildContext context, VoidCallback show) => Material(
    shape: RoundedRectangleBorder(
      borderRadius: context.shapes.mediumBorderRadius,
    ),
    child: InkWell(
      onTap: show,
      borderRadius: context.shapes.mediumBorderRadius,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        child: buttonBuilder(selected),
      ),
    ),
  );
}

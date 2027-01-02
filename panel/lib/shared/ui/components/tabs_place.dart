import "package:typewriter_panel/typewriter_panel.dart";

/// The tabs that stand in a [TabsPlace] now.
typedef PlacedTabs = ({
  List<TabEntry> tabs,
  String selected,
  ValueChanged<String>? onSelected,
});

/// Brings the tabs of what is shown in [child] to where a [PlacedTabStrip]
/// stands, such as the top of an inspector that stays while the rest scrolls.
///
/// Only the outermost tabs go there. Tabs inside one of their pages stay where
/// they are.
class TabsPlace extends StatefulWidget {
  const TabsPlace({required this.child, super.key});

  final Widget child;

  @override
  State<TabsPlace> createState() => TabsPlaceState();

  static TabsPlaceState? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_TabsPlaceScope>()?.place;
}

class TabsPlaceState extends State<TabsPlace> {
  final _shown = ValueNotifier<PlacedTabs?>(null);
  Object? _owner;

  /// The tab a person opened last. What is shown next opens there too if it has
  /// that tab, so they can go through many things at the same page.
  String? last;

  /// What a [PlacedTabStrip] shows.
  ValueListenable<PlacedTabs?> get shown => _shown;

  /// Shows [tabs] from the end of this frame on, until [owner] leaves or another
  /// one comes.
  void show(Object owner, PlacedTabs? tabs) {
    _owner = owner;
    _later(() {
      if (_owner == owner) _shown.value = tabs;
    });
  }

  void leave(Object owner) {
    if (_owner != owner) return;
    _owner = null;
    _later(() {
      if (_owner == null) _shown.value = null;
    });
  }

  void _later(VoidCallback change) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) change();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  void dispose() {
    _shown.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _TabsPlaceScope(place: this, child: widget.child);
}

/// Keeps the tabs below it where they are.
class TabsInPlace extends StatelessWidget {
  const TabsInPlace({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      _TabsPlaceScope(place: null, child: child);
}

class _TabsPlaceScope extends InheritedWidget {
  const _TabsPlaceScope({required this.place, required super.child});

  final TabsPlaceState? place;

  @override
  bool updateShouldNotify(_TabsPlaceScope oldWidget) =>
      place != oldWidget.place;
}

/// Shows the tabs that came to the [TabsPlace] around it. Without any it takes
/// no room.
class PlacedTabStrip extends StatelessWidget {
  const PlacedTabStrip({this.page, this.without, super.key});

  /// The color of the page below.
  final Color? page;

  /// Stands here while there are no tabs.
  final Widget? without;

  @override
  Widget build(BuildContext context) {
    final place = TabsPlace.maybeOf(context);
    final none = without ?? const SizedBox.shrink();
    if (place == null) return none;
    return ValueListenableBuilder(
      valueListenable: place.shown,
      builder: (context, shown, _) => shown == null
          ? none
          : TabStrip(
              tabs: shown.tabs,
              selected: shown.selected,
              onSelected: shown.onSelected,
              page: page,
            ),
    );
  }
}

import "package:typewriter_panel/typewriter_panel.dart";

/// Displays tree rows in a sliver list while applying keyed insertions and
/// removals from the previous row projection.
///
/// The widget owns only the animated row list. Search state and expansion
/// state remain owned by the controller, and row updates are reconciled by
/// [SearchTreeRow.key]. Animations honor the platform reduced motion setting.
///
/// Results that fill a gap, and gaps that take the place of dropped results,
/// change in place without moving. A row that changes its place keeps its state,
/// so the keyboard focus stays on the same result. Rows that come far out of
/// sight have their full height at once, so the list can scroll to them.
class SearchTreeAnimatedBody extends StatefulWidget {
  const SearchTreeAnimatedBody({
    required this.rows,
    required this.rowRenderers,
    required this.visibleRows,
    super.key,
  });

  final List<SearchTreeRow> rows;
  final Map<String, SearchResultRowBuilder> rowRenderers;
  final SearchVisibleRows visibleRows;

  @override
  State<SearchTreeAnimatedBody> createState() => _SearchTreeAnimatedBodyState();
}

class _SearchTreeAnimatedBodyState extends State<SearchTreeAnimatedBody>
    with TickerProviderStateMixin {
  final _listKey = GlobalKey<SliverAnimatedRowsState>();

  /// The keys that carry the state of a row along when its place changes.
  final _stateKeys = <String, GlobalKey>{};

  /// The keys of rows shown more than once, which cannot share one state.
  Set<String> _repeated = const {};
  late List<SearchTreeRow> _rows;
  var _disableAnimations = false;
  var _layout = SearchResultLayout.palette;

  Duration get _insertDuration => switch (_layout) {
    SearchResultLayout.palette => Duration.zero,
    SearchResultLayout.inline => 180.ms,
  };
  Duration get _deleteDuration => switch (_layout) {
    SearchResultLayout.palette => Duration.zero,
    SearchResultLayout.inline => 140.ms,
  };

  @override
  void initState() {
    super.initState();
    _rows = List.of(widget.rows);
    _syncStateKeys();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _disableAnimations = MediaQuery.disableAnimationsOf(context);
    _layout = SearchResultLayout.of(context);
  }

  @override
  void didUpdateWidget(SearchTreeAnimatedBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncRows(widget.rows);
  }

  void _syncRows(List<SearchTreeRow> nextRows) {
    final state = _listKey.currentState;
    if (state == null) {
      _rows = List.of(nextRows);
      _syncStateKeys();
      return;
    }

    _rows = fillSearchTreeGaps(previous: _rows, next: nextRows);
    final diff = diffSearchTreeRows(previous: _rows, next: nextRows);
    final nextByKey = {for (final row in nextRows) row.key: row};

    for (final removal in diff.removals) {
      final removed = _rows.removeAt(removal.index);
      // A row that only moves takes its state along to its new place.
      final stateKey = nextByKey.containsKey(removed.key)
          ? null
          : _stateKeys[removed.key];
      state.removeItem(
        removal.index,
        (context, animation) => _animatedRow(
          removed,
          animation,
          stateKey: stateKey,
          movedOn: nextByKey.containsKey(removed.key),
        ),
        duration: _durationOf(removed, _deleteDuration),
      );
    }

    final animated = <String>{};
    bool inSight(int index) =>
        index >= 0 &&
        index < _rows.length &&
        (animated.contains(_rows[index].key) ||
            _stateKeys[_rows[index].key]?.currentContext != null);
    for (final insertion in diff.insertions) {
      final index = insertion.index;
      final seen = _rows.isEmpty || inSight(index - 1) || inSight(index);
      if (seen) animated.add(insertion.row.key);
      _rows.insert(index, insertion.row);
      state.insertItem(
        index,
        duration: seen
            ? _durationOf(insertion.row, _insertDuration)
            : Duration.zero,
      );
    }

    for (var i = 0; i < _rows.length; i++) {
      _rows[i] = nextByKey[_rows[i].key] ?? _rows[i];
    }
    _syncStateKeys();
  }

  void _syncStateKeys() {
    final shown = <String>{};
    _repeated = {
      for (final row in _rows)
        if (!shown.add(row.key)) row.key,
    };
    _stateKeys.removeWhere(
      (key, _) => !shown.contains(key) || _repeated.contains(key),
    );
  }

  Key _stateKeyOf(SearchTreeRow row) =>
      row is SearchTreeGapRow || _repeated.contains(row.key)
      ? ValueKey(row.key)
      : _stateKeys.putIfAbsent(row.key, GlobalKey.new);

  Duration _durationOf(SearchTreeRow row, Duration duration) =>
      _disableAnimations || row is SearchTreeGapRow ? Duration.zero : duration;

  @override
  Widget build(BuildContext context) {
    return SliverAnimatedRows(
      key: _listKey,
      initialItemCount: _rows.length,
      itemBuilder: (context, index, animation) {
        final row = _rows[index];
        return _animatedRow(row, animation, stateKey: _stateKeyOf(row));
      },
    );
  }

  /// Without a [stateKey] the row shares no state with the same row at another
  /// place.
  Widget _animatedRow(
    SearchTreeRow row,
    Animation<double> animation, {
    Key? stateKey,
    bool movedOn = false,
  }) {
    final child = SearchTreeRowWidget(
      key: stateKey ?? ValueKey(row.key),
      row: row,
      rowRenderers: widget.rowRenderers,
      visibleRows: widget.visibleRows,
      vsync: this,
      movedOn: movedOn,
    );
    final key = ValueKey(row.key);
    return switch (_layout) {
      SearchResultLayout.palette => KeyedSubtree(key: key, child: child),
      SearchResultLayout.inline => _InlineRowTransition(
        key: key,
        animation: animation,
        child: child,
      ),
    };
  }
}

/// Opens and closes the room of a row without overshoot, so the rows around it
/// glide while a person types.
class _InlineRowTransition extends StatelessWidget {
  const _InlineRowTransition({
    required this.animation,
    required this.child,
    super.key,
  });

  final Animation<double> animation;
  final Widget child;

  @override
  Widget build(BuildContext context) => SizeTransition(
    sizeFactor: animation.drive(CurveTween(curve: Curves.easeInOutCubic)),
    child: FadeTransition(
      opacity: animation.drive(CurveTween(curve: const Interval(0.3, 1))),
      child: Padding(
        // Half of the gap between two rows.
        padding: EdgeInsets.symmetric(vertical: context.spacing.space1 / 2),
        child: child,
      ),
    ),
  );
}

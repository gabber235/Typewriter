import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// Looks at what a running panel has on screen, starting at its element.
extension type PanelSight(Element _root) {
  /// Every element that shows, outermost first.
  Iterable<Element> get _elements sync* {
    final left = [_root];
    while (left.isNotEmpty) {
      final element = left.removeLast();
      yield element;
      element.debugVisitOnstageChildren(left.add);
    }
  }

  /// Whether [material] draws something, and with a [resource] draws that.
  bool draws(skir.PresentationMaterial material, {skir.ResourceId? resource}) =>
      _elements.any((element) {
        final scope = switch (element.widget) {
          PortablePresentationNodeRenderer(:final scope) => scope,
          PortableResultContent(:final scope) => scope,
          // A field that is one search shows it without a node of its own.
          PortableSearchInput(:final scope) => scope,
          _ => null,
        };
        return scope != null &&
            scope.material == material &&
            (resource == null || scope.resource == resource);
      });

  /// Whether the sidebar lists what belongs to [resource].
  bool hasSidebar(skir.ResourceId resource) => _elements.any(
    (element) => switch (element.widget) {
      AuthoredResourceNavigator(resource: final listed) => listed == resource,
      ResourceTree(:final shape) => shape.owner.resource == resource,
      _ => false,
    },
  );

  /// Every value a form shows on its own.
  Iterable<skir.ValueLocation> get places sync* {
    for (final element in _elements) {
      if (element.widget case PortableLocationTarget(:final location?)) {
        yield location;
      }
    }
  }

  /// Opens everything that is folded, and tells whether anything was.
  bool unfold() {
    final folded = [
      for (final element in _elements)
        if (element.widget case final RevealingFold fold when fold.folded) fold,
    ];
    for (final fold in folded) {
      fold.onOpen();
    }
    return folded.isNotEmpty;
  }

  /// Whether a form shows the value at [location], or what it is a part of. The
  /// form as a whole does not count for one of its fields.
  bool hasPlace(skir.ValueLocation location) => _elements.any((element) {
    final place = switch (element.widget) {
      PortableLocationTarget(:final location) => location,
      _ => null,
    };
    return place != null &&
        place.resource == location.resource &&
        place.path.segments.isEmpty == location.path.segments.isEmpty &&
        location.path.isAtOrBelow(place.path);
  });

  /// What a person presses to change the value at [location], or null while the
  /// form does not show it. The buttons beside it, such as the one for a
  /// formula, are smaller.
  Pressable? controlAt(skir.ValueLocation location) {
    // A list may show its items in one control.
    Element? place;
    var depth = 0;
    for (final element in _elements) {
      if (element.widget case PortableLocationTarget(location: final shown?)
          when shown.resource == location.resource &&
              shown.path.segments.length > depth &&
              location.path.isAtOrBelow(shown.path)) {
        place = element;
        depth = shown.path.segments.length;
      }
    }
    if (place == null) return null;
    final controls = [
      for (final element in PanelSight(place)._elements)
        if (element.widget case final Pressable control
            when control.onPressed != null)
          (control, element.size?.width ?? 0),
    ];
    return maxBy(controls, (it) => it.$2)?.$1;
  }

  /// Whether a card, row or form of [id] shows.
  bool hasCard(SelectableIdentifier id) => _cardsOf(id).isNotEmpty;

  /// The cards of [id], also those a list made just past its edge.
  Iterable<Element> _cardsOf(SelectableIdentifier id) =>
      _elementsAhead.where((element) {
        final widget = element.widget;
        return widget is SelectableScope && widget.id == id;
      });

  Iterable<Element> get _elementsAhead sync* {
    final left = [_root];
    while (left.isNotEmpty) {
      final element = left.removeLast();
      yield element;
      element is SliverMultiBoxAdaptorElement
          ? element.visitChildren(left.add)
          : element.debugVisitOnstageChildren(left.add);
    }
  }

  /// Scrolls through the lists until one makes a card of [id], which it only
  /// does for what is near.
  Future<void> _look(SelectableIdentifier id, bool Function() isCurrent) async {
    final lists = [
      for (final element in _elements)
        if (element is StatefulElement)
          if (element.state case ScrollableState(:final position)
              when position.axis == Axis.vertical &&
                  position.hasContentDimensions &&
                  position.maxScrollExtent > 0)
            position,
    ];
    for (final list in lists) {
      final start = list.pixels;
      for (
        var at = 0.0;
        at < list.maxScrollExtent + list.viewportDimension;
        at += list.viewportDimension
      ) {
        list.jumpTo(min(at, list.maxScrollExtent));
        await WidgetsBinding.instance.endOfFrame;
        if (!isCurrent() || !_root.mounted || !list.hasPixels) return;
        if (_cardsOf(id).isNotEmpty) return;
      }
      list.jumpTo(start);
    }
  }

  /// Closes every search and picker that is open.
  void closeSearches() {
    for (final session in searches) {
      session.close();
    }
  }

  /// Every search and picker that is open.
  Set<PaletteSession> get searches => {
    for (final element in _elements)
      if (element.widget case PaletteScope(:final session) when session.isOpen)
        session,
  };

  /// Brings the cards of [id] to where nothing covers them, as soon as they
  /// hold still. A card that is free already stays where it is.
  Future<void> bringOut(
    SelectableIdentifier id, {
    required bool Function() isCurrent,
  }) async {
    Object? last;
    var still = 0;
    var missing = 0;
    for (var frame = 0; frame < _patience && still < _settled; frame++) {
      await WidgetsBinding.instance.endOfFrame;
      if (!isCurrent() || !_root.mounted) return;
      final now = [for (final card in _cardsOf(id)) _Card.of(card)?.standing]
          .join();
      still = now == last && now.isNotEmpty ? still + 1 : 0;
      last = now;
      if (now.isEmpty && ++missing % _missing == 0) {
        await _look(id, isCurrent);
        if (!isCurrent() || !_root.mounted) return;
      }
    }
    for (final card in _cardsOf(id).toList()) {
      await _Card.of(card)?.bringOut(isCurrent);
    }
  }

  /// How many frames a page gets to open and to come to rest.
  static const _patience = 90;

  /// After how many frames without a card a list may have it further down.
  static const _missing = 30;

  /// After how many frames in one place something rests.
  static const _settled = 4;
}

/// A card in a canvas or in a list, by where it is on screen.
sealed class _Card {
  const _Card(this.card, this.view);

  static _Card? of(Element element) {
    final card = element.findRenderObject();
    if (card is! RenderBox || !card.hasSize) return null;
    final viewer = element.findAncestorWidgetOfExactType<InteractiveViewer>();
    final controller = viewer?.transformationController;
    if (controller != null) {
      final box = element
          .findAncestorStateOfType<State<InteractiveViewer>>()
          ?.context
          .findRenderObject();
      return box is RenderBox
          ? _OnCanvas(card, box, element, controller)
          : null;
    }
    final list = Scrollable.maybeOf(element)?.context.findRenderObject();
    return list is RenderBox ? _InList(card, list, element) : null;
  }

  final RenderBox card;

  /// What it lies in.
  final RenderBox view;

  Rect _on(RenderBox box) => MatrixUtils.transformRect(
    box.getTransformTo(null),
    Offset.zero & box.size,
  );

  /// Where it is, and the room it has.
  Object get standing => (_on(card), free);

  /// The part of [view] that nothing lies over.
  Rect get free;

  Future<void> bringOut(bool Function() isCurrent);
}

final class _InList extends _Card {
  const _InList(super.card, super.view, this.element);

  final Element element;

  @override
  Rect get free => _on(view);

  @override
  Future<void> bringOut(bool Function() isCurrent) async {
    final room = free;
    final place = _on(card);
    if (place.top < room.top || place.bottom > room.bottom) {
      glideToMiddle(element);
    }
  }
}

final class _OnCanvas extends _Card {
  const _OnCanvas(super.card, super.view, this.element, this.camera);

  final Element element;
  final TransformationController camera;

  static const _margin = 32.0;
  static const _step = 8.0;
  static const _glide = Duration(milliseconds: 320);

  /// Side panels and sheets lie over a canvas, so this feels for where they
  /// start.
  @override
  Rect get free => _freeAbove([_on(view).center.dx]);

  /// The free part with its height measured at each of [columns], since a
  /// button may lie over one corner only.
  Rect _freeAbove(List<double> columns) {
    final all = _on(view);
    bool isFree(Offset at) {
      final hit = HitTestResult();
      WidgetsBinding.instance.hitTestInView(hit, at, View.of(element).viewId);
      return hit.path.any((it) => identical(it.target, view)) ||
          hit.path.any((it) => _isIn(it.target));
    }

    // Outwards from an open spot, since the canvas also shows in the strip
    // between a button and its edge.
    double edge(double from, double to, Offset Function(double at) point) {
      final by = from < to ? _step : -_step;
      var last = from;
      for (var at = from; (to - at) * by > 0; at += by) {
        if (!isFree(point(at))) return last;
        last = at;
      }
      return to;
    }

    final open = Offset(all.center.dx, all.top + all.height / 4);
    Offset across(double x) => Offset(x, open.dy);
    double up(double x) => edge(open.dy, all.top, (y) => Offset(x, y));
    double down(double x) => edge(open.dy, all.bottom, (y) => Offset(x, y));
    return Rect.fromLTRB(
      edge(open.dx, all.left, across),
      columns.map(up).max,
      edge(open.dx, all.right, across),
      columns.map(down).min,
    );
  }

  bool _isIn(HitTestTarget target) {
    if (target is! RenderObject) return false;
    for (RenderObject? node = target; node != null; node = node.parent) {
      if (identical(node, view)) return true;
    }
    return false;
  }

  /// How far a card from [start] to [end] has to go to be between [first] and
  /// [last]. One that is too large shows its start.
  static double _wayInto(double start, double end, double first, double last) {
    if (start < first || end - start > last - first) return first - start;
    return end > last ? last - end : 0;
  }

  @override
  Future<void> bringOut(bool Function() isCurrent) async {
    final place = _on(card);
    final wide = free.deflate(_margin);
    final aside = _wayInto(place.left, place.right, wide.left, wide.right);
    final room = _freeAbove([
      for (final x in [place.left, place.center.dx, place.right]) x + aside,
    ]).deflate(_margin);
    final way = Offset(
      aside,
      _wayInto(place.top, place.bottom, room.top, room.bottom),
    );
    if (way.distance < 1) return;
    final move =
        view.globalToLocal(place.topLeft + way) -
        view.globalToLocal(place.topLeft);
    final from = camera.value.clone();
    void at(double part) => camera.value = Matrix4.translationValues(
      move.dx * part,
      move.dy * part,
      0,
    )..multiply(from);

    if (MediaQuery.disableAnimationsOf(element)) return at(1);
    final binding = WidgetsBinding.instance;
    await binding.endOfFrame;
    final start = binding.currentSystemFrameTimeStamp;
    for (var part = 0.0; part < 1;) {
      if (!isCurrent() || !element.mounted) return;
      final gone = binding.currentSystemFrameTimeStamp - start;
      part = min(1, gone.inMicroseconds / _glide.inMicroseconds);
      at(Curves.easeInOutCubic.transform(part));
      await binding.endOfFrame;
    }
  }
}

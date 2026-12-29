import "package:typewriter_panel/typewriter_panel.dart";

/// What lies on what in a graph.
///
/// An element lies on a carrier while its middle is over it, and belongs to the
/// smallest carrier that holds it. A carrier lies only on a larger one, so
/// nothing ever carries what carries it. All of it follows from where the
/// elements are, and nothing is remembered.
final class GraphCarriers {
  GraphCarriers(Iterable<GraphElement> elements)
    : _elements = {for (final element in elements) element.id: element},
      _carriers = [
        for (final element in elements)
          if (element.carries) element,
      ].sortedBy<num>(_sizeOf);

  final Map<GraphIdentifier, GraphElement> _elements;

  /// From the smallest to the largest.
  final List<GraphElement> _carriers;

  static int _sizeOf(GraphElement element) => element.width * element.height;

  /// What [element] would lie on at [place], leaving out [except].
  GraphIdentifier? under(
    GraphElement element,
    GraphGridRect place, {
    Set<GraphIdentifier> except = const {},
  }) => _carriers
      .firstWhereOrNull(
        (carrier) =>
            carrier.id != element.id &&
            !except.contains(carrier.id) &&
            (!element.carries || _sizeOf(carrier) > _sizeOf(element)) &&
            carrier.place.holds(place.center),
      )
      ?.id;

  /// What [id] lies on now.
  GraphIdentifier? holderOf(GraphIdentifier id) => switch (_elements[id]) {
    final element? => under(element, element.place),
    null => null,
  };

  /// [ids] with everything that lies on them, however deep.
  Set<GraphIdentifier> withLoad(Set<GraphIdentifier> ids) {
    if (!_carriers.any((carrier) => ids.contains(carrier.id))) return ids;
    bool carried(GraphIdentifier id) {
      for (GraphIdentifier? at = id; at != null; at = holderOf(at)) {
        if (ids.contains(at)) return true;
      }
      return false;
    }

    return {
      for (final id in _elements.keys)
        if (carried(id)) id,
    };
  }

  /// What [moving] would lie on after a move by [by] that it does not lie on by
  /// being carried along.
  Set<GraphIdentifier> grounds(Set<GraphIdentifier> moving, (int, int) by) => {
    for (final id in moving)
      if (_elements[id] case final element? when element.takesFocus)
        if (!moving.contains(holderOf(id)))
          ?under(
            element,
            element.place.translate(by.$1, by.$2),
            except: moving,
          ),
  };
}

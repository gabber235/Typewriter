import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// One backend owned projection that can participate in a shared inspection.
///
/// The checked type information is shared by admission and presentation.
abstract interface class PortableMultiInspectionSurface {
  Object get id;

  ValueEditingRegistration get target;

  skir.TypeUse get rootType;

  CheckedEditorCatalog get catalog;

  bool isCompatibleWith(PortableMultiInspectionSurface other);

  PortablePresentationHost buildHost(
    List<PortableMultiInspectionSurface> members,
    EditOwner combinedOwner,
  );
}

/// A selectable resource that can be represented in the inspector.
///
/// This is the read only inspection boundary. Implementations create a
/// presentation from the supplied owner scope. [buildInspection] may add a
/// header. The local work session owns resource drafts; the supplied binding
/// scope leases those owners for the inspection graph.
abstract class InspectableSelectable<I extends SelectableIdentifier>
    extends Selectable<I> {
  const InspectableSelectable();

  /// Whether there is anything to see or change about it. A place that only
  /// holds other things opens no inspector, so its page keeps the room.
  bool get hasInspection => true;

  List<PortableMultiInspectionSurface> get portableMultiInspectionSurfaces =>
      const [];

  /// Builds the graph and optional resource header for this resource.
  InspectionContent buildInspection(InspectionBindingScope owners);

  /// Builds one inspection for all of [selection], of which this is the first,
  /// or null when they have nothing to show together. Each of them then shows
  /// its own inspection below the other.
  InspectionContent? buildSharedInspection(
    List<InspectableSelectable> selection,
  ) => null;
}

/// The presentation graph and optional header produced for one inspection.
///
/// The graph is consumed by [InspectionSession]. Any composite editor created
/// while building it must be registered through [InspectionBuildContext] so
/// the session can dispose it when the graph is replaced.
final class InspectionContent {
  const InspectionContent({
    this.header,
    this.host,
    this.additionalHosts = const [],
    this.body,
  }) : assert(host != null || additionalHosts.length > 0 || body != null);

  /// Says what the inspection is about. It stays in place while the rest
  /// scrolls, and what can be done stands right below it.
  final Widget? header;
  final PortablePresentationHost? host;
  final List<PortablePresentationHost> additionalHosts;
  final Widget? body;
}

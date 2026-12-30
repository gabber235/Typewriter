part of "authoring_session.dart";

@freezed
abstract class AuthoringSessionState with _$AuthoringSessionState {
  const factory AuthoringSessionState({
    skir.AuthoringState? snapshot,
    CheckedEditorCatalog? catalog,
    Object? failure,
  }) = _AuthoringSessionState;
}

extension AuthoringStateView on AuthoringSessionState {
  skir.CatalogGeneration? get generation => snapshot?.generation;

  Map<skir.ResourceId, skir.AuthoringResource> get resources => {
    for (final resource
        in snapshot?.resources.toList(growable: false) ??
            const <skir.AuthoringResource>[])
      resource.id: resource,
  };

  AuthoringDocument? get confirmedDocument {
    final source = snapshot;
    final checked = catalog;
    if (source == null ||
        checked == null ||
        source.generation != checked.snapshot.generation) {
      return null;
    }
    return AuthoringDocument.fromState(source, catalog: checked);
  }
}

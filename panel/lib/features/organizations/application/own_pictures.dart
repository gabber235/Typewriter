import "package:file_selector/file_selector.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "own_pictures.g.dart";

/// Whether the server has a place for own pictures. One without does not even
/// answer, since the part that would is not there.
@Riverpod(keepAlive: true)
Future<bool> storesOwnPictures(Ref ref) async {
  final session = ref.watch(resourceSessionProvider);
  final user = session.userId;
  if (user == null) return false;
  try {
    final response = await session.transport.ask(
      skir.CheckOrganizationPicturesRequest().operation(userId: user),
    );
    return response is skir.CheckOrganizationPicturesResponse_successWrapper;
  } on NatsClientException catch (failure) {
    if (failure.kind == NatsFailureKind.noResponders) return false;
    rethrow;
  }
}

/// The one switch of own pictures: without a place to store them nobody is
/// offered to choose one.
@riverpod
OwnPictures? ownPictures(Ref ref) {
  final offered = ref.watch(storesOwnPicturesProvider).value ?? false;
  return offered ? _ServerPictures(ref.watch(resourceSessionProvider)) : null;
}

/// Pictures from this computer that the server stores.
final class _ServerPictures implements OwnPictures {
  const _ServerPictures(this._session);

  final ResourceSession _session;

  @override
  Future<PickedFile?> choose() async {
    final file = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(
          label: "Pictures",
          extensions: ["png", "jpg", "jpeg", "webp", "gif", "bmp", "avif"],
          mimeTypes: ["image/*"],
          uniformTypeIdentifiers: ["public.image"],
          webWildCards: ["image/*"],
        ),
      ],
    );
    if (file == null) return null;
    return PickedFile(name: file.name, read: file.readAsBytes);
  }

  @override
  Future<String> store(Uint8List png) async {
    final response = await _session.transport.ask(
      skir.StoreOrganizationPictureRequest(png: skir.ByteString.copy(png))
          .operation(userId: _session.requireUserId()),
    );
    return switch (response) {
      skir.StoreOrganizationPictureResponse_successWrapper(:final value) =>
        value.logoUrl,
      skir.StoreOrganizationPictureResponse_pictureLimitErrorWrapper() =>
        throw const ToldFailure(
          "You added too many new pictures today. Add this one tomorrow, or "
          "use a drawn one.",
        ),
      skir.StoreOrganizationPictureResponse_pictureInvalidErrorWrapper() =>
        throw const ToldFailure(
          "This picture cannot be used. Choose another one.",
        ),
      skir.StoreOrganizationPictureResponse_internalErrorWrapper() =>
        throw ApiException.internalServerError(),
      skir.StoreOrganizationPictureResponse_unknown() =>
        throw ApiException.unknownResponseMessage(),
    };
  }
}

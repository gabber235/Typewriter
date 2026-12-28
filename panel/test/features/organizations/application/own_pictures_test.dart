import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

final _check = skir.CheckOrganizationPicturesRequest()
    .operation(userId: ada.id)
    .subject;
final _store = skir.StoreOrganizationPictureRequest(png: skir.ByteString.empty)
    .operation(userId: ada.id)
    .subject;

void main() {
  /// The place for own pictures of a server that answers a picture with
  /// [stored], or has no such place without it.
  Future<OwnPictures?> pictures({
    skir.StoreOrganizationPictureResponse Function(Uint8List png)? stored,
  }) async {
    final world = testWorld([signedIn(ada, organization: acme), userBackend()]);
    world.nats.registerHandler(_check, (_) {
      if (stored == null) {
        throw const NatsClientException(
          kind: NatsFailureKind.noResponders,
          message: "Nobody is there",
        );
      }
      return skir.CheckOrganizationPicturesResponse.serializer.toBytes(
        skir.CheckOrganizationPicturesResponse.createSuccess(),
      );
    });
    world.nats.registerHandler(_store, (bytes) {
      final request = skir.StoreOrganizationPictureRequest.serializer.fromBytes(
        bytes,
      );
      return skir.StoreOrganizationPictureResponse.serializer.toBytes(
        stored!(request.png.asUnmodifiableList),
      );
    });
    await world.initialized();
    await world.container.read(userIdProvider.future);
    world.watch(ownPicturesProvider);
    await world.container.read(storesOwnPicturesProvider.future);
    return world.container.read(ownPicturesProvider);
  }

  test("a server without a place for pictures offers none", () async {
    expect(await pictures(), isNull);
  });

  test("a picture goes to the server, which gives its address", () async {
    // More than a request may weigh that has no limit of its own.
    final png = Uint8List(900000)..[1] = 7;
    Uint8List? sent;
    final place = await pictures(
      stored: (png) {
        sent = png;
        return skir.StoreOrganizationPictureResponse.createSuccess(
          logoUrl: "https://pictures.test/a/512.webp",
        );
      },
    );

    expect(await place!.store(png), "https://pictures.test/a/512.webp");
    expect(sent, png);
  });

  test("too many pictures in a day are told as that", () async {
    final place = await pictures(
      stored: (_) =>
          skir.StoreOrganizationPictureResponse.createPictureLimitError(),
    );
    final draft = PictureDraft();
    addTearDown(draft.dispose);
    await draft.take(
      PickedFile(name: "logo.png", read: () async => onePixelPng),
    );

    await expectLater(
      draft.store(place),
      throwsA(
        isA<ToldFailure>().having(
          (it) => it.message,
          "message",
          contains("too many new pictures today"),
        ),
      ),
    );
  });

  test("an uploaded picture loads as small as it shows", () {
    const address = "https://pictures.test/a/512.webp";
    String loaded(String url, double pixels) =>
        (organizationPicture(url, pixels: pixels) as NetworkImage).url;

    expect(loaded(address, 80), "https://pictures.test/a/256.webp");
    expect(loaded(address, 296), address);
    expect(loaded("https://drawn.test/seed", 80), "https://drawn.test/seed");
  });
}

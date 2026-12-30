import "package:typewriter_panel/typewriter_panel.dart";

/// The picture a person chooses for an organization, until it is saved.
///
/// It begins with a drawn one, or with the picture at [address] of an
/// organization that has one. A [PictureField] changes it, a [DraftLogo] shows
/// it, and [store] gives the address to save.
class PictureDraft extends ChangeNotifier {
  PictureDraft({String? address})
    : _first = address,
      _address = address ?? _anotherDrawn();

  /// Nobody knows yet which picture is saved, see [begin].
  PictureDraft.unknown() : _address = "";

  String? _first;

  /// The picture that shows without one of the person's own.
  String get address => _address;
  String _address;

  /// The person's own picture, or null while they have none.
  OwnPicture? get own => _own;
  OwnPicture? _own;

  /// How [own] lies in its square.
  PictureFit get fit => _fit;
  PictureFit _fit = const PictureFit();

  /// Whether a hand moves the picture now, which it then follows at once.
  bool get held => _held;
  bool _held = false;

  /// Why the last file could not be used, or null.
  String? get problem => _problem;
  String? _problem;

  /// Whether it reads a file now.
  bool get reading => _reading != null;
  Object? _reading;

  /// Where [own] was stored the way it lies now.
  String? _stored;
  bool _gone = false;

  /// Whether it is another picture than the one that is saved.
  bool get changed => switch ((own, _stored)) {
    (null, _) => address != _first,
    (_, null) => true,
    (_, final stored) => stored != _first,
  };

  /// Takes the picture at [saved] as the first one, unless it has one. Nothing
  /// showed it before, so nobody hears of it.
  void begin(String saved) {
    _first ??= _address = saved;
  }

  /// Hears that the picture at [saved] is the saved one now, after a save here
  /// or elsewhere. What a person changed and did not save yet stays.
  void follow(String saved) {
    if (saved == _first) return;
    final untouched = !changed;
    _first = saved;
    if (untouched) {
      _show(null);
      _address = saved;
    }
    notifyListeners();
  }

  /// Goes back to the saved picture.
  void discard() {
    _address = _first ?? _address;
    removeOwn();
  }

  static String _anotherDrawn() =>
      generateOrganizationIconUrl(Random().nextInt(1000000).toString());

  /// Draws another picture. The old one stays until the new one is there, so
  /// nothing blinks.
  Future<void> drawAnother(BuildContext context) async {
    final next = _anotherDrawn();
    await precacheImage(organizationPicture(next), context, onError: (_, _) {});
    if (_gone) return;
    _address = next;
    _problem = null;
    notifyListeners();
  }

  /// Uses the picture in [file], or tells the [problem] with it. The last file
  /// a person gives wins, however long each takes to read.
  Future<void> take(PickedFile file) async {
    final reading = _reading = Object();
    _problem = null;
    notifyListeners();
    OwnPicture? picture;
    String? problem;
    try {
      picture = await readPicture(file);
    } on ToldFailure catch (failure) {
      problem = failure.message;
    } on Object catch (error) {
      debugPrint("Reading a picture failed: ${error.runtimeType}");
      problem = "${file.name} could not be opened. Choose another picture.";
    }
    if (_gone || _reading != reading) return picture?.dispose();
    _reading = null;
    _problem = problem;
    if (picture != null) {
      _show(picture);
      _fit = picture.firstFit;
    }
    notifyListeners();
  }

  void hold({required bool held}) {
    if (_held == held) return;
    _held = held;
    notifyListeners();
  }

  /// Moves the picture by [shift], in shares of its square.
  void move(Offset shift) => _place((fit, size) => fit.moved(shift, size));

  void zoomBy(double times) =>
      _place((fit, size) => fit.zoomed(fit.zoom * times, size));

  void zoomTo(double zoom) => _place((fit, size) => fit.zoomed(zoom, size));

  void _place(PictureFit Function(PictureFit fit, Size size) to) {
    final own = _own;
    if (own == null) return;
    final next = to(fit, own.size);
    if (next == fit) return;
    _fit = next;
    _stored = null;
    notifyListeners();
  }

  /// Goes back to the picture from before the person gave their own.
  void removeOwn() {
    _show(null);
    _problem = null;
    notifyListeners();
  }

  /// Begins with another drawn picture.
  void restart() {
    _address = _anotherDrawn();
    removeOwn();
  }

  /// The address of the picture. One of the person's own goes to [pictures]
  /// first, once for each way it lies.
  Future<String> store(OwnPictures? pictures) async {
    final own = _own;
    if (own == null) return address;
    if (_stored case final stored?) return stored;
    final fit = _fit;
    try {
      final stored = await pictures!.store(await cutPicture(own, fit));
      if (_own == own && _fit == fit) _stored = stored;
      return stored;
    } on ToldFailure {
      rethrow;
    } on Object catch (error) {
      debugPrint("Storing a picture failed: ${error.runtimeType}");
      throw const ToldFailure(
        "Your picture did not upload. Try again, or remove it.",
      );
    }
  }

  void _show(OwnPicture? next) {
    _own?.dispose();
    _own = next;
    _stored = null;
  }

  @override
  void dispose() {
    _gone = true;
    _own?.dispose();
    super.dispose();
  }
}

/// A [PictureDraft] for as long as the widget is there, which builds again
/// whenever it changes. It begins anew with another [address].
PictureDraft usePictureDraft({String? address}) {
  final draft = useMemoized(() => PictureDraft(address: address), [address]);
  useEffect(() => draft.dispose, [draft]);
  return useListenable(draft);
}

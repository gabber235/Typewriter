import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// Reads one collection of the Realm in ranges, over the saved state with the
/// unsaved edits of [editing].
///
/// The Realm decides which resources belong and their order. One read is out
/// at a time: an edit made meanwhile lets the running read finish, drops its
/// answer and reads again. The rows of the earlier state stay until the new ones
/// are complete, so rows of two states never mix and none goes away only because
/// it is read again.
///
/// The result is live. Once a list showed it, a change that would move its rows
/// waits until the list asks for the new order, while a removal and a new search
/// show at once. [LiveSearchRanges] decides which it is.
///
/// The first range is read for every search, and any other when a list comes near
/// it. Ranges far from what the list shows are dropped, and read again when it
/// comes back.
base class RealmCollectionReader extends ChangeNotifier {
  RealmCollectionReader({
    required this.editing,
    required this.read,
    required this._source,
  }) {
    editing.addListener(_workingChanged);
  }

  /// How many rows one read asks for.
  static const rangeSize = 100;

  final RealmEditing editing;
  final Future<skir.ReadCollectionResponse> Function(
    skir.ReadCollectionRequest request,
  )
  read;
  skir.CollectionReadSource _source;

  /// The text to search for; null when nobody waits for an answer.
  String? _text;

  /// Identifies the running read; any other read is retired.
  var _turn = 0;
  var _reading = false;

  /// A refresh waits for the running save, whose end starts the read again.
  var _waitsForSave = false;

  /// The ranges the list needs; every search starts with the first.
  var _wanted = const {0};

  /// What a list last showed of the found rows; null until it showed any.
  SearchDemand? _shownTo;
  _FoundRows? _found;
  String? _failure;
  var _lostAccess = false;
  OperationWorkspaceCapture? _capture;
  AuthoringDocument? _confirmed;

  /// The rows held of the result, each with its resource ID as row ID.
  SearchRanges<skir.ResourceId> get ranges =>
      (_found?.live ?? _nothingRead).shown;

  /// The resources of the held rows in the Realm's order.
  List<skir.ResourceId> get found {
    final resources = <skir.ResourceId>[];
    ranges.nodes((resource) {
      resources.add(resource);
      return null;
    });
    return resources;
  }

  /// Whether the held rows are in an earlier order than the Realm gives now.
  bool get orderWaits => _found?.live.orderWaits ?? false;

  bool get reading => _reading;

  String? get failure => _failure;

  /// Whether the last read failed because this reader may no longer see the
  /// rows.
  bool get lostAccess => _lostAccess;

  void search(String text) => searchIn(_source, text);

  /// Searches [source] for [text], and keeps reading it until the next search.
  @protected
  void searchIn(skir.CollectionReadSource source, String text) {
    cancel();
    _source = source;
    _text = text;
    unawaited(_read());
  }

  void cancel() {
    _turn++;
    _text = null;
    _reading = false;
    _waitsForSave = false;
    _wanted = const {0};
    _shownTo = null;
    _found = null;
    _failure = null;
    _lostAccess = false;
  }

  /// Reads the ranges near what a list shows, whose rows stay meanwhile. A
  /// running read takes a changed demand along. A failed range is read again only
  /// after the list went away from it and came back.
  void demand(SearchDemand demand) {
    if (_text == null) return;
    if (demand.newOrder) _showNewOrder(demand.kept);
    final found = _found;
    final wanted = found?.live.shown.wantedBy(demand);
    if (found == null || wanted == null) return;
    _shownTo = demand;
    if (setEquals(wanted, _wanted)) return;
    _wanted = wanted;
    if (_reading) return;
    if (found.live.nextRead(wanted) != null) {
      unawaited(_read());
      return;
    }
    final settled = found.settled(wanted, demand);
    if (identical(settled.live.shown, found.live.shown)) return;
    _found = settled;
    notifyListeners();
  }

  /// Shows the new order once the [kept] rows are found in it. Until then the
  /// earlier order stays.
  void _showNewOrder(Set<String> kept) {
    final found = _found;
    if (found == null || !found.live.orderWaits) return;
    final accepted = found.accepted(kept);
    // A running read does not know yet that the order was asked for.
    if (_reading || accepted.live.nextRead(_wanted) != null) {
      _found = accepted;
      unawaited(_read());
      return;
    }
    _found = accepted.settled(_wanted, _shownTo);
    notifyListeners();
  }

  void _workingChanged() {
    if (_text == null) return;
    if (_waitsForSave) {
      if (!editing.workspace.applying) unawaited(_read());
      return;
    }
    if (_holds(_capture)) return;
    // The running read sees the change when its answer arrives.
    if (_reading) return notifyListeners();
    unawaited(_read());
  }

  /// Reads until every wanted range is found in the current state.
  Future<void> _read() async {
    final turn = ++_turn;
    _reading = true;
    _waitsForSave = false;
    _failure = null;
    _lostAccess = false;
    var found = _found;
    OperationWorkspaceCapture? capture;
    var refusals = 0;
    try {
      while (true) {
        capture = null;
        capture = _currentCapture();
        if (found == null || !found.capture.sees(capture)) {
          final shown = _found;
          // An edit that was undone meanwhile leaves the shown rows true.
          found = shown != null && shown.capture.sees(capture)
              ? shown
              : _FoundRows(
                  capture,
                  shown?.live.restarted(seen: _shownTo != null) ?? _nothingRead,
                );
        }
        final next = found.live.nextRead(_wanted);
        if (next == null) {
          _found = found.settled(_wanted, _shownTo);
          _reading = false;
          return notifyListeners();
        }
        if (_found?.capture.sees(capture) ?? false) _found = found;
        notifyListeners();
        final rows = _rowsOf(
          await read(
            _request(
              _source,
              capture,
              _text!,
              next.from,
              rangeSize,
              among: next.among,
            ),
          ),
        );
        if (turn != _turn) return;
        if (rows != null) {
          found = found.answered(next, rows);
          continue;
        }
        if (++refusals == _maxRefusals) throw const _ChangingState();
        await editing.refreshConfirmed();
        if (turn != _turn) return;
        if (editing.workspace.applying && capture.sees(_currentCapture())) {
          _waitsForSave = true;
          return;
        }
      }
    } on Object catch (error) {
      if (turn != _turn) return;
      // Rows of a state that is gone would look like the current answer.
      final gone = capture == null || _found?.capture.sees(capture) != true;
      _fail(error, clears: gone || _losesAccess(error));
    }
  }

  void _fail(Object error, {required bool clears}) {
    if (clears) _found = null;
    _reading = false;
    _failure = "Realm search failed: $error";
    _lostAccess = _losesAccess(error);
    notifyListeners();
  }

  /// Asks once more whether [source] has the row of [resource] in the current
  /// state. When access is lost the held rows go too.
  @protected
  Future<bool> offers(
    skir.CollectionReadSource source,
    skir.ResourceId resource,
  ) => _settled((capture) async {
    final rows = _rowsOf(
      await read(_request(source, capture, "", 0, 1, among: [resource])),
    );
    return rows == null ? null : rows.total > 0;
  });

  /// What [ask] answers about the current state. It answers null when the
  /// Realm refused that state as old, and is then asked again.
  Future<T> _settled<T extends Object>(
    Future<T?> Function(OperationWorkspaceCapture capture) ask,
  ) async {
    try {
      for (var asked = 0; asked < _maxRefusals; asked++) {
        final capture = _currentCapture();
        final answer = await ask(capture);
        if (answer == null) {
          await editing.refreshConfirmed();
        } else if (capture.sees(_currentCapture())) {
          return answer;
        }
      }
      throw const _ChangingState();
    } on Object catch (error) {
      if (_text != null && _losesAccess(error)) {
        _turn++;
        _fail(error, clears: true);
      }
      rethrow;
    }
  }

  /// The unsaved edits over the saved state, captured once per state, since a
  /// capture compares every resource.
  OperationWorkspaceCapture _currentCapture() {
    if (_capture case final held? when _holds(held)) return held;
    final capture = editing.captureOperationContext();
    _confirmed = editing.workspace.confirmed;
    return _capture = capture;
  }

  /// Whether [capture], the last one taken, still is the current state.
  bool _holds(OperationWorkspaceCapture? capture) =>
      capture != null &&
      identical(capture.document, editing.document) &&
      identical(_confirmed, editing.workspace.confirmed);

  @override
  void dispose() {
    cancel();
    editing.removeListener(_workingChanged);
    super.dispose();
  }
}

/// The targets of one link, read as the collection the Realm makes of them.
final class RealmLinkTargets extends RealmCollectionReader
    implements PortableLinkTargets {
  RealmLinkTargets({
    required super.editing,
    required super.read,
    required this.link,
    required this.collection,
  }) : super(
         source: skir.CollectionReadSource.createLinkTargets(
           link: link,
           collection: collection,
         ),
       );

  final skir.ValueLocation link;
  final skir.PublishedCollection? collection;

  @override
  Future<bool> stillOffers(skir.ResourceId target) => offers(_source, target);
}

skir.ReadCollectionRequest _request(
  skir.CollectionReadSource source,
  OperationWorkspaceCapture capture,
  String text,
  int from,
  int limit, {
  required Iterable<skir.ResourceId>? among,
}) => skir.ReadCollectionRequest(
  generation: capture.document.generation,
  context: capture.context,
  source: source,
  search: text,
  range: skir.CollectionReadRange(from: from, limit: limit),
  among: among,
);

/// The answered rows, or null when the Realm refused the sent state as old.
skir.CollectionReadRows? _rowsOf(skir.ReadCollectionResponse response) =>
    switch (response) {
      skir.ReadCollectionResponse_rowsWrapper(:final value) => value,
      skir.ReadCollectionResponse_staleObservationErrorWrapper() ||
      skir.ReadCollectionResponse_catalogChangedErrorWrapper() => null,
      skir.ReadCollectionResponse_invalidErrorWrapper(:final value) =>
        throw _ReadRefused(value.messages),
      skir.ReadCollectionResponse_permissionDeniedErrorWrapper(:final value) =>
        throw _AccessDenied(value.messages),
      skir.ReadCollectionResponse_internalErrorWrapper() =>
        throw const _ReadRefused("the Realm could not complete it"),
      skir.ReadCollectionResponse_unknown() => throw const _ReadRefused(
        "the Realm returned an unknown answer",
      ),
    };

/// How often one read may be refused for an older saved state: a refresh
/// answers the first refusal, so a second means the state keeps changing.
const _maxRefusals = 2;

final class _ReadRefused implements Exception {
  const _ReadRefused(this.message);

  final String message;

  @override
  String toString() => message;
}

/// The Realm refused since the reader may not see the rows.
final class _AccessDenied extends _ReadRefused {
  const _AccessDenied(super.message);
}

/// Whether [error] says the reader may not see the rows, told by the transport
/// or by the Realm in its answer.
bool _losesAccess(Object error) =>
    isAccessRefusal(error) || error is _AccessDenied;

final class _ChangingState extends _ReadRefused {
  const _ChangingState() : super("saved resources keep changing, try again");
}

const _nothingRead = LiveSearchRanges<skir.ResourceId>(
  SearchRanges(
    size: RealmCollectionReader.rangeSize,
    gapId: "realm.collection.gap",
    idOf: _rowId,
  ),
  namesAtOnce: RealmCollectionReader.rangeSize,
);

String _rowId(skir.ResourceId resource) => resource.value;

/// The rows of a collection as they were read in what [capture] saw.
final class _FoundRows {
  const _FoundRows(this.capture, this.live);

  final OperationWorkspaceCapture capture;
  final LiveSearchRanges<skir.ResourceId> live;

  _FoundRows accepted(Set<String> kept) =>
      _FoundRows(capture, live.accepted(kept));

  _FoundRows answered(
    LiveSearchRead<skir.ResourceId> read,
    skir.CollectionReadRows answer,
  ) => _FoundRows(
    capture,
    live.answered(read, [
      for (final row in answer.rows)
        row.resource ??
            skir.ResourceId(
              value:
                  row.key.authoredString ??
                  (throw const _ReadRefused("a found row names no resource")),
            ),
    ], total: answer.total),
  );

  _FoundRows settled(Set<int> wanted, SearchDemand? demand) =>
      _FoundRows(capture, live.settled(wanted, demand: demand));
}

extension on OperationWorkspaceCapture {
  /// Whether [other] holds the same saved state and unsaved edits.
  bool sees(OperationWorkspaceCapture other) =>
      identical(this, other) ||
      (document.generation == other.document.generation &&
          context == other.context);
}

extension on skir.AuthoringInvalid {
  String get messages =>
      diagnostics.map((diagnostic) => diagnostic.message).join("\n");
}

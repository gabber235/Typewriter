import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook_workspace/data/authoring/published_catalog.dart";

/// Reads a [PublishedCatalog] once, in between the frames, so the window goes on
/// while it does.
final class CatalogReading extends ChangeNotifier {
  CatalogReading(this._steps);

  /// The engine and the extensions a server gets, over the example town and one
  /// definition of every kind of value.
  static final shipped = CatalogReading(
    () => PublishedCatalog.read(
      ExampleRealm.shipped,
      values: ExampleRealm.values,
    ),
  );

  /// The same with the conformance extension and its own content.
  static final conformance = CatalogReading(
    () => PublishedCatalog.read(
      ExampleRealm.conformance,
      others: [ExampleRealm.content],
      values: ExampleRealm.values,
    ),
  );

  final Iterable<({double done, PublishedCatalog? catalog})> Function() _steps;

  /// The catalog, or null while it is still being read.
  PublishedCatalog? get catalog => _catalog;
  PublishedCatalog? _catalog;

  /// How much of it is read, from 0 to 1.
  double get done => _done;
  var _done = 0.0;

  /// Why it could not be read.
  AsyncError<void>? get failure => _failure;
  AsyncError<void>? _failure;

  var _started = false;

  /// How long it may keep the window waiting.
  static const _stretch = Duration(milliseconds: 24);

  /// Reads it, unless something already does.
  Future<void> start() async {
    if (_started) return;
    _started = true;
    try {
      // What tells that it is being read comes first.
      await WidgetsBinding.instance.endOfFrame;
      final busy = Stopwatch()..start();
      for (final step in _steps()) {
        _done = step.done;
        _catalog = step.catalog;
        if (busy.elapsed < _stretch) continue;
        notifyListeners();
        await Future<void>.delayed(Duration.zero);
        busy.reset();
      }
    } on Object catch (error, trace) {
      _failure = AsyncError(error, trace);
    }
    notifyListeners();
  }
}

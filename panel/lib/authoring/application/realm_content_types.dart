import "dart:async";

import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "realm_content_types.g.dart";

/// Asks the Realm what the types mean that content decides, in one request for
/// everything that is shown.
///
/// It asks again when the working document changes. The last answer counts
/// until the next one is there, so nothing that shows it goes away in between,
/// and an answer never replaces that of a later question.
@riverpod
class RealmContentTypes extends _$RealmContentTypes {
  /// A value can be typed letter by letter, so what it changes is asked when
  /// the typing rests. A link or another type is asked at once.
  static const _rest = Duration(milliseconds: 250);
  static const _slow = Duration(milliseconds: 400);
  static const _retry = Duration(seconds: 5);

  final _shown = <Object, Set<skir.ResourceId>>{};
  late RealmEditing _editing;
  AuthoringDocument? _seen;
  Timer? _next;
  Timer? _noticed;
  var _asked = 0;
  var _answered = 0;

  @override
  ContentTypes build(AuthoringScope scope) {
    final editing = _editing = ref.watch(realmEditingProvider(scope))
      ..addListener(_changed);
    _seen = editing.state.working;
    ref.onDispose(() {
      editing.removeListener(_changed);
      _next?.cancel();
      _noticed?.cancel();
    });
    _askAfter(Duration.zero);
    return const ContentTypes();
  }

  /// Starts to look after [resource] for as long as [viewer] shows it.
  void show(Object viewer, skir.ResourceId resource) {
    final before = _resources;
    (_shown[viewer] ??= {}).add(resource);
    if (!before.contains(resource)) _askAfter(Duration.zero);
  }

  void leave(Object viewer) => _shown.remove(viewer);

  Set<skir.ResourceId> get _resources => {
    for (final resources in _shown.values) ...resources,
  };

  void _changed() {
    final before = _seen;
    final now = _editing.state.working;
    if (now == null || identical(before, now)) return;
    _seen = now;
    if (_shown.isEmpty) return;
    if (before == null || !before.hasSameTypesAs(now)) {
      return _askAfter(Duration.zero);
    }
    if (!mapEquals(before.entries, now.entries)) _askAfter(_rest);
  }

  void _askAfter(Duration wait) {
    _next?.cancel();
    _next = Timer(wait, () => unawaited(_ask()));
  }

  Future<void> _ask() async {
    final resources = _resources;
    if (resources.isEmpty || _editing.state.working == null) return;
    final question = ++_asked;
    _noticed ??= Timer(_slow, () => state = state.copyWith(late: true));
    try {
      final types = await resolveRealmContentTypes(
        editing: _editing,
        resolve: ref
            .read(authoredResourceCommandsProvider(scope))
            .types
            .resolve,
        resources: resources,
      );
      if (!ref.mounted || question < _answered) return;
      if (types == null) return _askAfter(_retry);
      _answered = question;
      _noticed?.cancel();
      _noticed = null;
      state = types;
    } on Object {
      // What is known stays, and the editors stay usable with it.
      if (ref.mounted && question == _asked) _askAfter(_retry);
    }
  }
}

extension on AuthoringDocument {
  /// Whether [other] has the same resources with the same types and links.
  bool hasSameTypesAs(AuthoringDocument other) {
    if (!listEquals(links, other.links)) return false;
    if (identical(entries, other.entries)) return true;
    if (entries.length != other.entries.length) return false;
    return entries.entries.every((entry) {
      final before = entry.value.content;
      final now = other.entries[entry.key]?.content;
      return now != null &&
          (identical(before, now) ||
              before.configuration == now.configuration &&
                  before.types == now.types);
    });
  }
}

import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "kept_places.freezed.dart";
part "kept_places.g.dart";

/// Somewhere in a Realm a person can be: what is [open], and what they
/// [selected] there.
@freezed
abstract class RealmPlace with _$RealmPlace {
  const factory RealmPlace({
    required skir.ResourceId open,
    @Default([]) List<skir.ResourceId> selected,
  }) = _RealmPlace;

  const RealmPlace._();

  /// The place of [resource]: itself when it opens, and otherwise where it is
  /// shown, with it selected. Null when nothing in [document] shows it.
  static RealmPlace? of(AuthoringDocument document, skir.ResourceId resource) {
    if (document.entry(resource) == null) return null;
    final (open, selected) = switch (document.open(resource)) {
      HomeTarget(:final selected) => (document.homeSection, selected),
      ResourceTarget(:final routed, :final selected) => (routed, selected),
    };
    return open == null
        ? null
        : RealmPlace(open: open, selected: [if (selected != open) ?selected]);
  }

  /// Where a person is who has [open] open with [selected]. One thing that is
  /// selected is what they are at, wherever it opens.
  static RealmPlace at(
    AuthoringDocument document,
    skir.ResourceId open,
    Iterable<skir.ResourceId> selected,
  ) {
    final others = selected.where((id) => id != open).toList();
    final one = others.length == 1 ? of(document, others.single) : null;
    return one ?? RealmPlace(open: open, selected: others);
  }

  /// What the place is about: the one thing that is selected, or the page.
  skir.ResourceId get about => selected.length == 1 ? selected.single : open;

  bool existsIn(AuthoringDocument document) => document.entry(about) != null;
}

/// A [place] a person keeps at hand. Its last [name] still tells what it was
/// when somebody deleted it.
@freezed
abstract class KeptPlace with _$KeptPlace {
  const factory KeptPlace({required RealmPlace place, required String name}) =
      _KeptPlace;

  const KeptPlace._();

  /// Null for what this version does not understand.
  static KeptPlace? fromJson(Object? json) => switch (json) {
    {
      "open": final String open,
      "selected": final List<Object?> selected,
      "name": final String name,
    } =>
      KeptPlace(
        place: RealmPlace(
          open: skir.ResourceId(value: open),
          selected: [
            for (final id in selected)
              if (id is String) skir.ResourceId(value: id),
          ],
        ),
        name: name,
      ),
    _ => null,
  };

  Map<String, Object> toJson() => {
    "open": place.open.value,
    "selected": [for (final id in place.selected) id.value],
    "name": name,
  };
}

/// The rows of places a person has.
enum PlaceShelf {
  /// Each place has a number that stays the same, so a hand can learn it. One
  /// that is taken out leaves its number free.
  pinned,

  /// What was opened, one after the other without a gap.
  tabs,
}

/// The places a person keeps at hand in a Realm on this device, by number. A
/// number that is free holds null.
@riverpod
class KeptPlaces extends _$KeptPlaces {
  /// One for each digit.
  static const most = 9;

  static String storageKey(
    String user,
    AuthoringScope scope,
    PlaceShelf shelf,
  ) => "kept_places:${shelf.name}:$user:${scope.realmId.id}";

  @override
  List<KeptPlace?> build(AuthoringScope scope, PlaceShelf shelf) {
    final user = ref.watch(userIdProvider).value;
    if (user == null) return const [];
    final saved = readKept(
      ref.watch(deviceStorageProvider),
      storageKey(user, scope, shelf),
    );
    return saved is List<Object?>
        ? _tidied(saved.take(most).map(KeptPlace.fromJson))
        : const [];
  }

  int? numberOf(RealmPlace place) {
    final index = state.indexWhere((it) => it?.place == place);
    return index < 0 ? null : index;
  }

  /// Keeps [kept], at the number [at] or else at the first one that is free,
  /// and returns its number. What stood at [at] goes to where [kept] was, or to
  /// a free number. Null when every number is taken. Tabs make room instead.
  int? keep(KeptPlace kept, {int? at}) {
    final places = [...state];
    final before = numberOf(kept.place);
    if (at == null && before != null) return before;
    if (shelf == PlaceShelf.tabs) {
      if (before != null) {
        places.removeAt(before);
      } else if (places.length == most) {
        places.removeAt(_longestAgo(places));
      }
      _save(places..insert(min(at ?? places.length, places.length), kept));
      return numberOf(kept.place);
    }
    final full = !places.contains(null) && places.length >= most;
    if (at == null && full) return null;
    final free = places.contains(null) ? places.indexOf(null) : places.length;
    final to = min(at ?? free, most - 1);
    while (places.length <= to) {
      places.add(null);
    }
    final pushed = places[to];
    if (before != null) {
      places[before] = pushed;
    } else if (pushed != null && !full) {
      final spare = places.indexOf(null);
      spare < 0 ? places.add(pushed) : places[spare] = pushed;
    }
    places[to] = kept;
    _save(places);
    return numberOf(kept.place);
  }

  /// Lets go of the place at [index].
  void takeOut(int index) {
    if (index < state.length) _save([...state]..[index] = null);
  }

  /// The tab a person had open longest ago. Those they never opened go first.
  int _longestAgo(List<KeptPlace?> places) {
    final recent = [
      for (final place in ref.read(recentPlacesProvider(scope))) place.resource,
    ];
    int age(int index) {
      final at = recent.indexOf(places[index]!.place.open);
      return at < 0 ? recent.length : at;
    }

    return Iterable<int>.generate(places.length)
        .reduce((oldest, index) => age(index) > age(oldest) ? index : oldest);
  }

  List<KeptPlace?> _tidied(Iterable<KeptPlace?> places) {
    if (shelf == PlaceShelf.tabs) return places.nonNulls.toList();
    final all = places.toList();
    while (all.isNotEmpty && all.last == null) {
      all.removeLast();
    }
    return all;
  }

  void _save(List<KeptPlace?> places) {
    state = _tidied(places);
    final user = ref.read(userIdProvider).value;
    if (user == null) return;
    ref
        .read(deviceStorageProvider)
        .setItem(storageKey(user, scope, shelf), jsonEncode(state));
  }
}

/// How each page of a Realm was left since the panel opened: what was selected
/// on it, and in [viewOf] where it was scrolled and zoomed.
class LeftPages {
  final _views = <skir.ResourceId, PageStorageBucket>{};
  final _selected = <skir.ResourceId, List<skir.ResourceId>>{};

  PageStorageBucket viewOf(skir.ResourceId page) =>
      _views.putIfAbsent(page, PageStorageBucket.new);

  /// What was selected on [page], which may be nothing. Null when nobody chose
  /// anything there yet.
  List<skir.ResourceId>? selectedOn(skir.ResourceId page) => _selected[page];

  void select(skir.ResourceId page, List<skir.ResourceId> selected) =>
      _selected[page] = selected;
}

@Riverpod(keepAlive: true)
LeftPages leftPages(Ref ref, AuthoringScope scope) => LeftPages();

/// Where the person is in [scope], or null while nothing is open.
@riverpod
RealmPlace? placeNow(Ref ref, AuthoringScope scope) {
  final open = ref.watch(routedResourceProvider(scope));
  final selected = [
    for (final id in ref.watch(selectionProvider))
      if (id is AuthoringResourceIdentifier && id.scope == scope) id.resourceId,
  ];
  return ref.watch(
    workingAuthoringDocumentProvider(scope).select((document) {
      final value = document.value;
      return value == null || open == null || value.entry(open) == null
          ? null
          : RealmPlace.at(value, open, selected);
    }),
  );
}

/// Goes between places far apart.
@Riverpod(keepAlive: true)
class PlaceTravel extends _$PlaceTravel {
  /// The last way a person went here.
  ({RealmPlace from, RealmPlace to})? _last;

  @override
  void build(AuthoringScope scope) {}

  /// Opens [place] the way it was left.
  Future<void> go(RealmPlace place) async {
    final from = ref.read(placeNowProvider(scope));
    final left = ref.read(leftPagesProvider(scope));
    final again = switch (place.selected) {
      [] => left.selectedOn(place.open)?.toList(),
      [_] => null,
      final several => several,
    };
    if (!await ref
        .read(realmSurfaceNavigationProvider)
        .open(scope, place.about)) {
      return;
    }
    if (!ref.mounted) return;
    if (from != null && from != place) _last = (from: from, to: place);
    if (again == null) return;
    final document = ref.read(workingAuthoringDocumentProvider(scope)).value;
    final there = again.where((id) => document?.entry(id) != null).toList();
    if (there.isEmpty && again.isNotEmpty) return;
    ref.read(selectionProvider.notifier).selectAll([
      for (final id in there) AuthoringResourceIdentifier.inScope(scope, id),
    ]);
  }

  /// Whether a person is at [place]. A page they kept is where they are
  /// whatever they select on it.
  bool isAt(RealmPlace place) => place.holds(ref.read(placeNowProvider(scope)));

  /// Goes to [place], or back to where the person came from when they are there
  /// already. One key then goes to and fro between two places.
  Future<void> hop(RealmPlace place) async {
    if (!isAt(place)) return go(place);
    final last = _last;
    final before = last != null && last.to == place
        ? last.from
        : switch (ref.read(realmJourneyProvider(scope)).before) {
            final before? => RealmPlace(open: before),
            null => null,
          };
    if (before != null) await go(before);
  }
}

extension PlaceHolds on RealmPlace {
  /// Whether somebody who is at [now] is at this place.
  bool holds(RealmPlace? now) =>
      now == this || selected.isEmpty && now?.open == open;
}

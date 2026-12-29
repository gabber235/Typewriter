// Travelling outlives what started it, and only reads once where a person is and
// what the document holds. It keeps neither of them alive.
// ignore_for_file: riverpod_lint/only_use_keep_alive_inside_keep_alive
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

/// The places a person keeps at hand in a Realm on this device, by number. A
/// number belongs to the place a person gave it, so a hand can learn it. One
/// that is free holds null.
@riverpod
class KeptPlaces extends _$KeptPlaces {
  /// One for each digit.
  static const most = 9;

  static String storageKey(String user, AuthoringScope scope) =>
      "kept_places:$user:${scope.realmId.id}";

  @override
  List<KeptPlace?> build(AuthoringScope scope) {
    final user = ref.watch(userIdProvider).value;
    if (user == null) return const [];
    final saved = readKept(
      ref.watch(deviceStorageProvider),
      storageKey(user, scope),
    );
    return saved is List<Object?>
        ? _tidied(saved.take(most).map(KeptPlace.fromJson))
        : const [];
  }

  int? numberOf(RealmPlace place) {
    final index = state.indexWhere((it) => it?.place == place);
    return index < 0 ? null : index;
  }

  /// Keeps [kept] at the number [at]. A place that has a number already trades
  /// it with what stands there. Another one takes the place of that.
  void keep(KeptPlace kept, int at) {
    final before = numberOf(kept.place);
    final places = [...state];
    while (places.length <= at) {
      places.add(null);
    }
    if (before != null) places[before] = places[at];
    places[at] = kept;
    restore(places);
  }

  /// Lets go of the place at [index].
  void takeOut(int index) {
    if (index < state.length) restore([...state]..[index] = null);
  }

  /// Keeps exactly [places], such as those from before a change.
  void restore(List<KeptPlace?> places) {
    state = _tidied(places);
    final user = ref.read(userIdProvider).value;
    if (user == null) return;
    ref
        .read(deviceStorageProvider)
        .setItem(storageKey(user, scope), jsonEncode(state));
  }

  List<KeptPlace?> _tidied(Iterable<KeptPlace?> places) {
    final all = places.toList();
    while (all.isNotEmpty && all.last == null) {
      all.removeLast();
    }
    return all;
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

  final _brought = <skir.ResourceId, List<skir.ResourceId>>{};

  /// [things] came to stand on [page] while a person was elsewhere, so it opens
  /// with them.
  void bring(
    skir.ResourceId page,
    List<skir.ResourceId> things, {
    required BuildContext context,
  }) {
    _brought[page] = things;
    select(page, things);
    GraphCamera.sendTo(viewOf(page), context, {
      for (final id in things) GraphIdentifier(id.value),
    });
  }

  /// What was brought to [page] since it was open last. It tells once.
  List<skir.ResourceId> takeBrought(skir.ResourceId page) =>
      _brought.remove(page) ?? const [];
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

  /// Opens [place] the way it was left. What a person drags comes along.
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

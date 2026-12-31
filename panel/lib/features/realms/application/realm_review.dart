import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "realm_review.g.dart";

/// The part of a review a person looks at.
enum ReviewFocus {
  all,

  /// What stands in the way of publishing, or may not be meant.
  concerns,
  added,
  changed,
  removed;

  bool admits(ReviewedResource reviewed) => switch (this) {
    all => true,
    concerns => reviewed.isBroken || reviewed.isDoubtful,
    added => reviewed.kind == ReviewedKind.added,
    changed => reviewed.kind == ReviewedKind.changed,
    removed => reviewed.kind == ReviewedKind.removed,
  };
}

extension ReviewedConcerns on ReviewedResource {
  /// Whether it has to be fixed before anything can go out.
  bool get isBroken =>
      kind == ReviewedKind.waiting ||
      findings.any(
        (finding) => finding.severity == skir.DiagnosticSeverity.error,
      );

  /// Whether it can go out, but something about it looks wrong.
  bool get isDoubtful => !isBroken && findings.isNotEmpty;
}

/// One line of the outline of a review.
@immutable
sealed class ReviewLine {
  const ReviewLine();

  /// What a person is on when they choose it, or null for a mere heading.
  Object? get id;

  /// What it stands for, in the order of the outline.
  List<ReviewedResource> get resources;
}

/// Names the lines below it, such as those with a problem.
final class ReviewHeadingLine extends ReviewLine {
  const ReviewHeadingLine(this.title, this.resources, {required this.severe});

  final String title;

  /// Whether nothing can go out before these are fixed.
  final bool severe;

  @override
  final List<ReviewedResource> resources;

  @override
  Object? get id => null;
}

/// Keeps what needs a look apart from the rest.
final class ReviewGapLine extends ReviewLine {
  const ReviewGapLine();

  @override
  Object? get id => null;

  @override
  List<ReviewedResource> get resources => const [];
}

/// A book, or a page in it, with what changed there.
final class ReviewPlaceLine extends ReviewLine {
  const ReviewPlaceLine({
    required this.place,
    required this.depth,
    required this.open,
    required this.resources,
  });

  /// Null for what is not in the realm any more, and neither is its place.
  final skir.ResourceId? place;
  final int depth;
  final bool open;

  @override
  final List<ReviewedResource> resources;

  @override
  Object get id => ("place", place);
}

/// One resource that changed.
final class ReviewedLine extends ReviewLine {
  const ReviewedLine(this.reviewed, {required this.depth, this.last = false});

  final ReviewedResource reviewed;
  final int depth;

  /// Whether it is the last of what needs the same kind of look.
  final bool last;

  @override
  Object get id => reviewed.id;

  @override
  List<ReviewedResource> get resources => [reviewed];
}

/// Everything that changed in a realm, by the book and the page it is in.
///
/// It works out the name, the differences and the place of a resource when
/// something asks for them, and remembers them, so a review of a thousand
/// resources opens as fast as one of three.
final class RealmReview {
  RealmReview({required this.resources, required this.document});

  final List<ReviewedResource> resources;

  /// The realm as it is now, or null while that still loads.
  final AuthoringDocument? document;

  /// The most a person takes in as one list, without searching or going
  /// through it by place.
  static const _fewResources = 8;
  static const _fewFields = 12;

  /// Whether a list to read from top to bottom does not do.
  late final bool isLarge =
      resources.length > _fewResources ||
      resources
              .where((it) => it.kind == ReviewedKind.changed)
              .map((it) => differencesOf(it).length)
              .sum >
          _fewFields;

  /// With more than this, pages start closed: a person then sees every page at
  /// a glance before they go into one.
  static const _glance = 40;

  late final Map<skir.ResourceId, ReviewedResource> _byId = {
    for (final reviewed in resources) reviewed.id: reviewed,
  };
  final _appearances = <skir.ResourceId, skir.ResourceAppearance?>{};
  final _differences = <skir.ResourceId, List<FieldDifference>>{};
  final _parts = <skir.ResourceId, List<ToldPart>>{};
  final _texts = <skir.ResourceId, String>{};
  final _places =
      <skir.ResourceId, ({skir.ResourceId? book, skir.ResourceId? page})>{};
  final _declared = <(skir.TypeSelection, skir.PresentationRole), bool>{};

  /// Finding it goes through the whole realm.
  late final skir.ResourceId? _root = document?.realmRoot;

  int count(ReviewFocus focus) => resources.where(focus.admits).length;

  /// How many books and pages something changed in.
  late final ({int books, int pages}) reach = () {
    final books = <skir.ResourceId>{};
    final pages = <skir.ResourceId>{};
    for (final reviewed in resources) {
      final (:book, :page) = placeOf(reviewed.id);
      if (page != null) pages.add(page);
      if (book != null && _hasNavigator(book)) books.add(book);
    }
    return (books: books.length, pages: pages.length);
  }();

  skir.AuthoringRecord? _recordOf(skir.ResourceId id) =>
      document?.resource(id) ?? _byId[id]?.published?.record;

  skir.ResourceAppearance? appearanceOf(skir.ResourceId id) =>
      _appearances.putIfAbsent(id, () {
        final record = _recordOf(id);
        return record == null ? null : document?.catalog.appearanceOf(record);
      });

  String labelOf(skir.ResourceId id) =>
      appearanceOf(id)?.name ??
      (document == null ? "Loading" : "Removed resource");

  /// Every field of [reviewed] that is not what the players have. Something
  /// new or removed tells every field it has.
  List<FieldDifference> differencesOf(ReviewedResource reviewed) =>
      _differences.putIfAbsent(reviewed.id, () {
        final now = document?.resource(reviewed.id);
        final before = reviewed.published?.record;
        final found = switch (reviewed.kind) {
          ReviewedKind.added when now != null => fieldsAdded(now),
          ReviewedKind.removed when before != null => fieldsRemoved(before),
          ReviewedKind.changed when now != null && before != null =>
            differencesBetween(before, now),
          _ => const <FieldDifference>[],
        };
        // Something new or gone tells where it is by its place already.
        return reviewed.kind == ReviewedKind.changed
            ? found
            : [
                for (final it in found)
                  if (!_ownerEnds.contains(
                    (it.after ?? it.before)?.authoredLink?.endpoint,
                  ))
                    it,
              ];
      });

  /// What changed in [reviewed] in words, by the part it is in. What names
  /// something new or gone is not told, since its name stands above it.
  List<ToldPart> partsOf(ReviewedResource reviewed) =>
      _parts.putIfAbsent(reviewed.id, () {
        final document = this.document;
        final record =
            document?.resource(reviewed.id) ?? reviewed.published?.record;
        if (document == null || record == null) return const [];
        final found = differencesOf(reviewed);
        if (reviewed.kind == ReviewedKind.changed) {
          return toldParts(found, document, record.configuration);
        }
        final label = appearanceOf(reviewed.id)?.label;
        return toldParts(
          found.where(
            (it) => (it.after ?? it.before)?.describe(document) != label,
          ),
          document,
          record.configuration,
        );
      });

  /// The ends of ownerships at which something links to its owner.
  late final Set<skir.EndpointId> _ownerEnds = {
    for (final it in document!.catalog.ownershipRelations) it.member.id,
  };

  /// The book something is in and the page of that book. Something that is a
  /// book or a page itself is its own place.
  ({skir.ResourceId? book, skir.ResourceId? page}) placeOf(
    skir.ResourceId id,
  ) => _places.putIfAbsent(id, () => _findPlace(id));

  ({skir.ResourceId? book, skir.ResourceId? page}) _findPlace(
    skir.ResourceId id,
  ) {
    final document = this.document;
    if (document == null) return (book: null, page: null);
    final around = <skir.ResourceId>{};
    skir.ResourceId? next = id;
    while (next != null &&
        next != _root &&
        _recordOf(next) != null &&
        around.add(next)) {
      next = document.relations.ownerOf(next) ?? _formerOwners[next];
    }
    final page = around.firstWhereOrNull(_hasSurface);
    if (page == null) return (book: null, page: null);
    final book =
        around.skipWhile((it) => it != page).firstWhereOrNull(_hasNavigator) ??
        page;
    return (book: book, page: book == page ? null : page);
  }

  bool _hasNavigator(skir.ResourceId id) =>
      _declares(id, skir.PresentationRole.navigator);

  bool _hasSurface(skir.ResourceId id) =>
      _hasNavigator(id) || _declares(id, skir.PresentationRole.workspace);

  bool _declares(skir.ResourceId id, skir.PresentationRole role) {
    final type = _recordOf(id)?.configuration;
    return type != null &&
        _declared.putIfAbsent((
          type,
          role,
        ), () => document!.catalog.declaresPresentation(type, role));
  }

  /// What owned the resources that are gone, as the published records tell:
  /// from the link they had to their owner, or the one their owner had to them.
  late final Map<skir.ResourceId, skir.ResourceId> _formerOwners = () {
    final ownerships = document!.catalog.ownershipRelations;
    final toMember = {for (final it in ownerships) it.owner.id};
    final owners = <skir.ResourceId, skir.ResourceId>{};
    for (final reviewed in resources) {
      final record = reviewed.published?.record;
      if (record == null) continue;
      for (final field in record.fields) {
        for (final value in [
          field.value,
          ...?field.value.authoredItems?.map((item) => item.value),
        ]) {
          final link = value.authoredLink;
          final target = link?.target.resource;
          if (link == null || target == null) continue;
          if (_ownerEnds.contains(link.endpoint)) owners[reviewed.id] = target;
          if (toMember.contains(link.endpoint)) {
            owners.putIfAbsent(target, () => reviewed.id);
          }
        }
      }
    }
    return owners;
  }();

  /// Where every resource stands in the realm, from its first book to its last.
  late final Map<skir.ResourceId, int> _order = () {
    final order = <skir.ResourceId, int>{};
    final relations = document?.relations;
    final root = _root;
    if (relations == null || root == null) return order;
    final open = [root];
    while (open.isNotEmpty) {
      final id = open.removeLast();
      if (order.containsKey(id)) continue;
      order[id] = order.length;
      open.addAll(relations.ownedBy(id).reversed);
    }
    return order;
  }();

  bool _matches(ReviewedResource reviewed, List<String> words) {
    final text = _texts.putIfAbsent(reviewed.id, () {
      final (:book, :page) = placeOf(reviewed.id);
      return [
        labelOf(reviewed.id),
        ?appearanceOf(reviewed.id)?.label,
        if (page != null) labelOf(page),
        if (book != null) labelOf(book),
        for (final finding in reviewed.findings) finding.message,
        for (final difference in differencesOf(reviewed)) ...[
          difference.names.join(" "),
          ?difference.before?.describe(document!),
          ?difference.after?.describe(document!),
        ],
      ].join("\n").toLowerCase();
    });
    return words.every(text.contains);
  }

  /// The outline as [view] shows it: first what needs a look, then every book.
  List<ReviewLine> outline(ReviewView view) {
    final words = view.typed.toLowerCase().split(RegExp(r"\s+"))
      ..removeWhere((word) => word.isEmpty);
    final shown = [
      for (final reviewed in resources)
        if (view.focus.admits(reviewed) &&
            (words.isEmpty || _matches(reviewed, words)))
          reviewed,
    ];
    final broken = shown.where((it) => it.isBroken).toList();
    final doubtful = shown.where((it) => it.isDoubtful).toList();
    final fine = shown.where((it) => it.findings.isEmpty && !it.isBroken);

    final books = <skir.ResourceId?, _Shelf>{};
    for (final reviewed in fine) {
      final (:book, :page) = placeOf(reviewed.id);
      final shelf = books[book] ??= _Shelf();
      shelf.all.add(reviewed);
      if (page == null) {
        shelf.own.add(reviewed);
      } else {
        (shelf.pages[page] ??= []).add(reviewed);
      }
    }
    int place(skir.ResourceId? id) => _order[id] ?? _order.length;
    int byPlace(ReviewedResource a, ReviewedResource b) =>
        place(a.id).compareTo(place(b.id));

    // What a person searched for is what they want to see.
    final pagesOpen = words.isNotEmpty || shown.length <= _glance;
    bool isOpen(skir.ResourceId? id, {required bool initially}) =>
        initially != view.folded.contains(id);

    return [
      if (broken.isNotEmpty) ...[
        ReviewHeadingLine("Fix before you publish", broken, severe: true),
        for (final reviewed in broken)
          ReviewedLine(reviewed, depth: 0, last: reviewed == broken.last),
        if (doubtful.isNotEmpty || books.isNotEmpty) const ReviewGapLine(),
      ],
      if (doubtful.isNotEmpty) ...[
        ReviewHeadingLine("Look at these", doubtful, severe: false),
        for (final reviewed in doubtful)
          ReviewedLine(reviewed, depth: 0, last: reviewed == doubtful.last),
        if (books.isNotEmpty) const ReviewGapLine(),
      ],
      for (final MapEntry(key: book, value: shelf)
          in books.entries.toList().sortedBy<num>((it) => place(it.key))) ...[
        ReviewPlaceLine(
          place: book,
          depth: 0,
          open: isOpen(book, initially: true),
          resources: shelf.all..sort(byPlace),
        ),
        if (isOpen(book, initially: true)) ...[
          for (final reviewed in shelf.own..sort(byPlace))
            ReviewedLine(reviewed, depth: 1),
          for (final MapEntry(key: page, value: items)
              in shelf.pages.entries.toList().sortedBy<num>(
                (it) => place(it.key),
              ))
            // A page nothing else changed on needs no place of its own.
            if (items case [final only] when only.id == page)
              ReviewedLine(only, depth: 1)
            else ...[
              ReviewPlaceLine(
                place: page,
                depth: 1,
                open: isOpen(page, initially: pagesOpen),
                resources: items..sort(byPlace),
              ),
              if (isOpen(page, initially: pagesOpen))
                for (final reviewed in items) ReviewedLine(reviewed, depth: 2),
            ],
        ],
      ],
    ];
  }
}

class _Shelf {
  final all = <ReviewedResource>[];
  final own = <ReviewedResource>[];
  final pages = <skir.ResourceId, List<ReviewedResource>>{};
}

/// How a person looks at a review. It stays while they go and fix something,
/// so they come back to where they were.
@immutable
final class ReviewView {
  const ReviewView({
    this.typed = "",
    this.focus = ReviewFocus.all,
    this.chosen,
    this.folded = const {},
  });

  final String typed;
  final ReviewFocus focus;

  /// The [ReviewLine.id] they are on, or null while they did not choose.
  final Object? chosen;

  /// The places that are not as they start: open ones they closed, and closed
  /// ones they opened.
  final Set<skir.ResourceId?> folded;
}

@riverpod
class RealmReviewView extends _$RealmReviewView {
  @override
  ReviewView build(AuthoringScope scope) => const ReviewView();

  /// Other lines come, so the first of them is the one they are on.
  void search(String typed) {
    if (typed.trim() == state.typed) return;
    state = ReviewView(typed: typed.trim(), focus: state.focus);
  }

  void look(ReviewFocus focus) =>
      state = ReviewView(typed: state.typed, focus: focus);

  void choose(Object? line) => state = ReviewView(
    typed: state.typed,
    focus: state.focus,
    folded: state.folded,
    chosen: line,
  );

  void fold(skir.ResourceId? place) => state = ReviewView(
    typed: state.typed,
    focus: state.focus,
    chosen: ("place", place),
    folded: state.folded.contains(place)
        ? {...state.folded.where((it) => it != place)}
        : {...state.folded, place},
  );
}

import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/src/authoring/application/application.dart";
import "package:typewriter_testkit/src/authoring/example_realm.dart";
import "package:typewriter_testkit/src/authoring/example_values.dart";
import "package:typewriter_testkit/src/authoring/formatted_text.dart";
import "package:typewriter_testkit/src/core/trait.dart";
import "package:typewriter_testkit/src/core/world.dart";
import "package:typewriter_testkit/src/doubles/realm.dart";
import "package:typewriter_testkit/src/traits/session.dart";

/// A Book titled [title], identified by its snake cased title.
Book book(String title, {List<skir.ResourceId> tags = const []}) => Book(
  bookId: skir.ResourceId(value: "book:${title.snakeCase()}"),
  title: title,
  icon: "mdi:book",
  color: Colors.blue,
  tagIds: tags,
);

/// A Tag named [name] in [color], identified by its snake cased name.
Tag tag(
  String name, {
  Color color = Colors.teal,
  List<skir.ResourceId> parents = const [],
}) => Tag(
  tagId: skir.ResourceId(value: "tag:${name.snakeCase()}"),
  name: name,
  color: color,
  parentIds: parents,
);

/// A Page named [name], owned by [book] when given.
Page page(
  String name, {
  Book? book,
  String chapter = "",
  String kind = "page",
}) => Page(
  kind: kind,
  pageId: skir.ResourceId(value: "page:${name.snakeCase()}"),
  name: name,
  bookId: book?.bookId,
  chapter: chapter,
);

/// A scene named [name] whose timeline shows [tracks], identified by its
/// snake cased name. With a [book] it is one of its pages, in its [chapter].
Scene scene(
  String name, {
  List<Track> tracks = const [],
  Book? book,
  String chapter = "",
}) => Scene(
  sceneId: skir.ResourceId(value: "scene:${name.snakeCase()}"),
  name: name,
  bookId: book?.bookId,
  chapter: chapter,
  tracks: tracks,
);

/// A track named [name] holding [cues], identified by its snake cased name.
/// Its [kind] can also be "viewTrack", "personTrack", "wordsTrack",
/// "lightTrack" or "soundTrack".
Track track(String name, {List<Cue> cues = const [], String kind = "track"}) =>
    Track(
      kind: kind,
      trackId: skir.ResourceId(value: "track:${name.snakeCase()}"),
      name: name,
      cues: cues,
    );

/// A cue named [name] spanning the frames [from] to [to], identified by its
/// snake cased name. Its [kind] can also be "viewCue", "personCue", "wordsCue",
/// "lightCue" or "soundCue". Only a "wordsCue" [says] something. The frames of the
/// [cues] it holds count from [from].
Cue cue(
  String name, {
  required int from,
  required int to,
  String kind = "cue",
  String? says,
  List<Cue> cues = const [],
}) => Cue(
  kind: kind,
  says: says,
  cueId: skir.ResourceId(value: "cue:${name.snakeCase()}"),
  name: name,
  startFrame: from,
  endFrame: to,
  cues: cues,
);

/// A cue named [name] that happens in the frame [at], identified by its snake
/// cased name.
Cue moment(String name, {required int at, String kind = "cue"}) => Cue(
  kind: kind,
  cueId: skir.ResourceId(value: "cue:${name.snakeCase()}"),
  name: name,
  startFrame: at,
);

/// A Realm named [name] in the signed in user's organization, holding
/// [books], [tags] and [pages] in its Library and tags sections. Each of
/// [scenes] is a page of its book, or without one a section of its own.
/// Without a location, the panel opens at its home.
///
/// [catalog] replaces the [libraryCatalog] the resources are typed by.
Trait realm({
  String name = "Main",
  List<Book> books = const [],
  List<Tag> tags = const [],
  List<Page> pages = const [],
  List<Scene> scenes = const [],
  CheckedEditorCatalog? catalog,
}) => _Realm(
  RealmSeed(
    name: name,
    books: books,
    tags: tags,
    pages: pages,
    scenes: scenes,
    catalog: catalog,
  ),
);

/// A Realm named [name] whose saved content is [document], for content the
/// library catalog cannot describe, such as resources of an extension.
Trait realmServing(AuthoringDocument document, {String name = "Main"}) =>
    _Realm(RealmSeed(name: name, saved: document));

/// Ada signed in to Acme, whose Realm named [name] holds [document].
List<Trait> adaServing(AuthoringDocument document, {String name = "Main"}) => [
  signedIn(ada, organization: acme),
  realmServing(document, name: name),
];

/// A Realm named [name] on the real definitions of the engine and its
/// extensions, holding the example content the Kotlin side wrote: created
/// resources start as the Realm starts them, its operations work, and its
/// formulas are completed and explained as the Realm answered. Everything a
/// story or test finds in it comes from [ExampleRealm].
///
/// The Realm has the [definitions] of [ExampleRealm.shipped] unless given.
/// [content] on them replaces what they come with, such as an
/// [exampleLibrary] or an [exampleRealmWith] more in it, and [review] is what the
/// Realm said when asked to publish it.
Trait exampleRealm({
  String name = "Main",
  AuthoringDocument? content,
  skir.PublicationView? review,
  ExampleDefinitions? definitions,
}) {
  final published = definitions ?? ExampleRealm.shipped;
  return _Realm(
    RealmSeed(
      name: name,
      saved: content ?? published.content.document,
      review: review,
      starts: published.starts,
      operations: published.operations,
      answers: published.answers,
    ),
  );
}

/// The worlds an [AuthoredDraft] is edited in.
extension AuthoredDraftWorlds on AuthoredDraft {
  /// Ada in Acme, whose Realm holds this draft.
  List<Trait> get served => adaServing(draft.toDocument());

  /// [served], with every save held until the test answers it.
  List<Trait> get servedHeld => [...served, heldSaves];
}

final class _Realm extends Trait {
  const _Realm(this.seed);

  final RealmSeed seed;

  @override
  Slot get slot => Slot.realm;

  @override
  String get description => "realm(${seed.name})";

  @override
  void applyTo(WorldBuilder world) => world.realm = seed;
}

/// The Realm offers [operations] on every resource.
Trait operations(List<RealmOperation> operations) => _Operations(operations);

final class _Operations extends Trait {
  const _Operations(this.operations);

  final List<RealmOperation> operations;

  @override
  Slot get slot => Slot.operations;

  @override
  String get description => "operations(${operations.join(", ")})";

  @override
  void applyTo(WorldBuilder world) => world.operations = operations;
}

/// Someone else saves [change] to the Realm [after] the panel opened.
Trait remoteChange(
  void Function(AuthoringEdit edit) change, {
  Duration after = Duration.zero,
}) => _RemoteChange(change, after);

final class _RemoteChange extends Trait {
  const _RemoteChange(this.change, this.after);

  final void Function(AuthoringEdit edit) change;
  final Duration after;

  @override
  Slot get slot => const Slot("remote change");

  @override
  String get description => "remoteChange(after: $after)";

  @override
  void applyTo(WorldBuilder world) => world.onStart(
    (started) => started.schedule(
      after,
      () => started.requireRealm.remoteChange(change),
    ),
  );
}

/// Someone else saves [change] just before the first save of the panel arrives,
/// so that save is a conflict.
Trait someoneElseSavesFirst(void Function(AuthoringEdit edit) change) =>
    _SomeoneElseSavesFirst(change);

final class _SomeoneElseSavesFirst extends Trait {
  const _SomeoneElseSavesFirst(this.change);

  final void Function(AuthoringEdit edit) change;

  @override
  Slot get slot => const Slot("someone else saves first");

  @override
  String get description => "someoneElseSavesFirst";

  @override
  void applyTo(WorldBuilder world) =>
      world.onStart((started) => started.requireRealm.savedFirst = change);
}

/// The person at the panel changes [resource] with [mine] as it opens, while
/// someone else just saved [theirs], so it opens with a conflict to settle.
Trait bothChange(
  skir.ResourceId resource, {
  required void Function(AuthoringEdit edit) mine,
  required void Function(AuthoringEdit edit) theirs,
}) => _BothChange(resource, mine, theirs);

final class _BothChange extends Trait {
  const _BothChange(this.resource, this.mine, this.theirs);

  final skir.ResourceId resource;
  final void Function(AuthoringEdit edit) mine;
  final void Function(AuthoringEdit edit) theirs;

  @override
  Slot get slot => const Slot("both change");

  @override
  String get description => "bothChange($resource)";

  @override
  void applyTo(WorldBuilder world) => world.onStart((started) {
    final container = started.container;
    final realm = started.requireRealm;
    realm.savedFirst = theirs;
    final editing = realmEditingProvider(realm.scope);
    // Work that is not saved yet keeps the panel from going anywhere, so it
    // waits until the page is there and edits.
    final waiting = Timer.periodic(const Duration(milliseconds: 100), (timer) {
      if (!container.read(editing.exists) ||
          container.read(userIdProvider).value == null) {
        return;
      }
      final form = container.read(editing).attach(resource);
      if (!form.control.canEdit) return form.dispose();
      timer.cancel();
      form.edit(label: "Change", apply: mine);
      started.addCleanup(form.dispose);
      unawaited(form.save());
    });
    started.addCleanup(waiting.cancel);
  });
}

/// The Realm answers saves only when the test does, through
/// [FakeRealm.saves]: a slow, refused or lost reply.
const Trait heldSaves = _HeldSaves();

/// The Realm shows formatted text the way a player reads it.
const Trait formatsText = _FormatsText();

final class _FormatsText extends Trait {
  const _FormatsText();

  @override
  Slot get slot => const Slot("computations");

  @override
  String get description => "formatsText";

  @override
  void applyTo(WorldBuilder world) => world.onStart(
    (started) =>
        started.requireRealm.answerComputation = (_, payload) async =>
            formattedText(payload.authoredString ?? ""),
  );
}

/// Every other Realm of the organization opens as well, with the same content.
const Trait everyRealmOpens = _EveryRealmOpens();

final class _EveryRealmOpens extends Trait {
  const _EveryRealmOpens();

  @override
  Slot get slot => const Slot("other realms");

  @override
  String get description => "everyRealmOpens";

  @override
  void applyTo(WorldBuilder world) =>
      world.onStart((started) => started.requireRealm.servesEveryRealm = true);
}

final class _HeldSaves extends Trait {
  const _HeldSaves();

  @override
  Slot get slot => const Slot("saves");

  @override
  String get description => "heldSaves";

  @override
  void applyTo(WorldBuilder world) =>
      world.onStart((started) => started.requireRealm.holdSaves = true);
}

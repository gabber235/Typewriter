import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";

/// Realms of every size on the real definitions, for the stories of the
/// library and of a book.
final _tags = [
  for (final (index, (name, color)) in const [
    ("Main story", Color(0xff009688)),
    ("Side quest", Color(0xff3f51b5)),
    ("Village life", Color(0xffef6c00)),
    ("Combat", Color(0xffc62828)),
    ("Needs voices", Color(0xff6a1b9a)),
    ("Winter event", Color(0xff0288d1)),
    ("Translated", Color(0xffad1457)),
    ("First chapter free", Color(0xfff9a825)),
    ("Written together with the players", Color(0xff2e7d32)),
  ].indexed)
    Tag(
      tagId: skir.ResourceId(value: "tag:$index"),
      name: name,
      color: color,
      placement: GraphPlacement(x: index * 5, y: 0, width: 4, height: 1),
    ),
];

const _titles = [
  ("The Lost Village", "material-symbols:cottage", Color(0xff3f51b5)),
  ("Atlas of Echoes", "material-symbols:map", Color(0xff795548)),
  (
    "What the Lighthouse Keeper Never Told Anybody",
    "material-symbols:lightbulb",
    Color(0xff00796b),
  ),
  ("Market Days", "material-symbols:storefront", Color(0xffef6c00)),
  ("Beyond the Walls", "material-symbols:forest", Color(0xff2e7d32)),
  ("The Iron Court", "material-symbols:shield", Color(0xff455a64)),
  ("Letters from the North", "material-symbols:mail", Color(0xff0277bd)),
  ("Crown of Salt", "material-symbols:diamond", Color(0xffad1457)),
];

Trait _realm({
  required List<Tag> tags,
  required List<Book> books,
  required List<Page> pages,
}) => exampleRealm(
  content: exampleLibrary(books: books, tags: tags, pages: pages),
);

skir.ResourceId _bookId(int index) => skir.ResourceId(value: "book:$index");

/// How many tags one book after another has.
const _tagsOfBook = [1, 3, 0, 9, 2];

/// A realm with [count] books, of which the first ones have the most pages.
Trait libraryOf(int count) => _realm(
  tags: count == 0 ? const [] : _tags,
  books: [
    for (var index = 0; index < count; index++)
      Book(
        bookId: _bookId(index),
        title: index < _titles.length
            ? _titles[index].$1
            : "${_titles[index % _titles.length].$1} "
                  "${index ~/ _titles.length + 1}",
        icon: _titles[index % _titles.length].$2,
        color: _titles[index % _titles.length].$3,
        tagIds: [
          for (
            var tag = 0;
            tag < _tagsOfBook[index % _tagsOfBook.length];
            tag++
          )
            _tags[(index + tag) % _tags.length].tagId,
        ],
      ),
  ],
  pages: [
    for (var index = 0; index < count; index++)
      for (var page = 0; page < max(0, 24 - index * 5); page++)
        Page(
          pageId: skir.ResourceId(value: "page:$index:$page"),
          bookId: _bookId(index),
          name: "Scene ${page + 1}",
          chapter: "Act ${page ~/ 6 + 1}",
        ),
  ],
);

/// The book the stories of a page tree open.
final openBook = _bookId(0);

/// The page those stories have open.
final openPage = skir.ResourceId(value: "page:open");

const _places = [
  "Harbour",
  "Old mill",
  "Town hall",
  "Lighthouse",
  "Catacombs",
  "Smugglers’ tunnel",
];

const _scenes = [
  "Arrival",
  "A stranger at the well",
  "Talk to the smith",
  "The missing key",
  "Nightfall",
  "What the baker saw",
  "Ambush",
  "Reward",
];

Trait _inBook(List<Page> pages) => _realm(
  tags: _tags,
  books: [
    Book(
      bookId: openBook,
      title: _titles.first.$1,
      icon: _titles.first.$2,
      color: _titles.first.$3,
      tagIds: [_tags.first.tagId],
    ),
  ],
  pages: pages,
);

Page _page(String id, String name, String chapter) => Page(
  pageId: skir.ResourceId(value: "page:$id"),
  bookId: openBook,
  name: name,
  chapter: chapter,
);

/// A book as most people have it: two acts with a few places.
final everydayBook = _inBook([
  _page("prologue", "Prologue", ""),
  for (final (index, scene) in _scenes.take(4).indexed)
    _page(index == 1 ? "open" : "harbour$index", scene, "Act 1.Harbour"),
  _page("market", "Market", "Act 1"),
  for (final (index, scene) in _scenes.skip(4).indexed)
    _page("mill$index", scene, "Act 2.Old mill"),
  _page("finale", "Finale", "Act 2"),
  _page("epilogue", "Epilogue", ""),
]);

/// Two thousand pages in ten acts.
final hugeBook = _inBook([
  for (var index = 0; index < 2000; index++)
    _page(
      index == 730 ? "open" : "$index",
      "${_scenes[index % _scenes.length]} ${index ~/ _scenes.length + 1}",
      "Act ${index ~/ 200 + 1}.${_places[index ~/ 25 % _places.length]}",
    ),
]);

/// A book with chapters in chapters, ten levels deep.
final deepBook = () {
  const chapters = [
    "The north",
    "Kingdom of Varn",
    "Capital",
    "Lower district",
    "Harbour quarter",
    "Smugglers’ tunnel",
    "Second gate",
    "Flooded hall",
    "Behind the altar",
    "The sealed chamber",
  ];
  return _inBook([
    _page("start", "Before the journey", ""),
    for (var depth = 1; depth <= chapters.length; depth++)
      for (final (index, scene) in _scenes.take(depth.isEven ? 3 : 2).indexed)
        _page(
          depth == chapters.length && index == 1 ? "open" : "$depth:$index",
          scene,
          chapters.take(depth).join("."),
        ),
    _page("end", "The way home", ""),
  ]);
}();

/// A book before its first page.
final emptyBook = _inBook(const []);

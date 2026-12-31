import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook_workspace/data/authoring/published_catalog.dart";

/// What the folders of the explorer stand for.
enum CatalogOrder {
  source("Source"),
  type("Type"),
  place("Place");

  const CatalogOrder(this.label);

  final String label;

  /// The folders around [part], outermost first, or null when this order leaves
  /// it out: only presentations have a place, and only types a family.
  List<String>? foldersOf(PublishedPart part) => switch ((this, part)) {
    (source, PublishedLook(:final role)) => [part.source.title, role.title],
    (source, PublishedTypePart(:final family)) => [part.source.title, family],
    (type, PublishedTypePart(:final family)) => [family],
    (place, PublishedLook(:final role)) => [role.title],
    (type, PublishedLook()) || (place, PublishedTypePart()) => null,
  };
}

extension CatalogSourceTitle on CatalogSource {
  /// Its name as a person writes it, such as "Engine core".
  String get title => name.sentenceCase();
}

extension PresentationRoleTitle on skir.PresentationRole {
  /// Its name as a person writes it, such as "Resource search result".
  String get title =>
      kind.name.replaceFirst(RegExp(r"Const$"), "").sentenceCase();
}

/// One line of the list of the explorer.
sealed class CatalogLine {
  const CatalogLine({required this.depth});

  final int depth;

  /// Stays the same while the list around it changes.
  String get key;
}

final class CatalogFolderLine extends CatalogLine {
  const CatalogFolderLine({
    required super.depth,
    required this.path,
    required this.count,
    required this.open,
  });

  final List<String> path;

  /// How many parts it holds, also in the folders in it.
  final int count;
  final bool open;

  String get name => path.last;

  @override
  String get key => keyOf(path);

  static String keyOf(List<String> path) => "folder ${path.join("\n")}";
}

final class CatalogPartLine extends CatalogLine {
  const CatalogPartLine({
    required super.depth,
    required this.part,
    required this.folder,
  });

  final PublishedPart part;

  /// The key of the folder it is in.
  final String folder;

  @override
  String get key => part.key;
}

/// The lines of the list over [parts]. Folders are closed unless [open] holds
/// their key; while someone looks for [words] every folder with a match is open.
List<CatalogLine> catalogLines(
  Iterable<PublishedPart> parts, {
  required CatalogOrder order,
  required Set<String> open,
  String words = "",
}) {
  final wanted = words.toLowerCase().split(RegExp(r"\s+"))
    ..removeWhere((word) => word.isEmpty);
  final root = _Folder(const []);
  for (final part in parts) {
    final folders = order.foldersOf(part);
    if (folders == null) continue;
    final match = _matchOf(part, wanted);
    if (match == null) continue;
    var folder = root..first ??= part;
    for (final name in folders) {
      folder.count++;
      folder = (folder.folders[name] ??= _Folder([...folder.path, name]))
        ..first ??= part
        ..foundIn(match);
    }
    folder.count++;
    folder.parts.add((part, match));
  }

  final lines = <CatalogLine>[];
  void list(_Folder folder, int depth) {
    for (final inner in folder.inOrder) {
      final key = CatalogFolderLine.keyOf(inner.path);
      final isOpen = wanted.isNotEmpty || open.contains(key);
      lines.add(
        CatalogFolderLine(
          depth: depth,
          path: inner.path,
          count: inner.count,
          open: isOpen,
        ),
      );
      if (isOpen) list(inner, depth + 1);
    }
    final key = CatalogFolderLine.keyOf(folder.path);
    for (final (part, _) in folder.partsInOrder) {
      lines.add(CatalogPartLine(depth: depth, part: part, folder: key));
    }
  }

  list(root, 0);
  return lines;
}

/// How many of [parts] hold all of [words] and have a place in [order].
int matchesIn(
  Iterable<PublishedPart> parts,
  CatalogOrder order,
  String words,
) => catalogLines(
  parts,
  order: order,
  open: const {},
  words: words,
).whereType<CatalogPartLine>().length;

/// Where the words a person looks for are, best first.
enum _Match { wholeName, name, elsewhere }

/// Where [part] holds all of [words], or null when it does not.
_Match? _matchOf(PublishedPart part, List<String> words) {
  if (words.isEmpty) return _Match.elsewhere;
  final name = part.name.toLowerCase();
  if (name == words.join(" ")) return _Match.wholeName;
  if (words.every(name.contains)) return _Match.name;
  final text = [
    name,
    part.source.title,
    part.about,
    switch (part) {
      PublishedLook(:final role) => role.title,
      PublishedTypePart(:final family) => family,
    },
  ].join(" ").toLowerCase();
  return words.every(text.contains) ? _Match.elsewhere : null;
}

final class _Folder {
  _Folder(this.path);

  final List<String> path;
  final folders = <String, _Folder>{};
  final parts = <(PublishedPart, _Match)>[];
  int count = 0;

  /// The best match in it.
  _Match best = _Match.elsewhere;

  void foundIn(_Match match) {
    if (match.index < best.index) best = match;
  }

  /// What was looked for by its name comes before what only mentions it.
  List<(PublishedPart, _Match)> get partsInOrder => parts.sortedByCompare(
    (it) => (it.$2.index, it.$1.name.toLowerCase()),
    _byRank,
  );

  static int _byRank((int, String) one, (int, String) other) =>
      one.$1 != other.$1
      ? one.$1.compareTo(other.$1)
      : one.$2.compareTo(other.$2);

  /// The part it was made for, which tells what kind of folder it is.
  PublishedPart? first;

  /// The Realm comes first, then the engine and its extensions. In them the
  /// places in which the panel draws something, in the order of the catalog, and
  /// then the families by name. A search puts the best match first.
  List<_Folder> get inOrder => folders.values.sortedByCompare(
    (it) => (it.best.index * 1000 + _rank(it), it.path.last.toLowerCase()),
    _byRank,
  );

  static int _rank(_Folder folder) => switch (folder.first) {
    // Folders in it, so it is a source.
    final part? when folder.folders.isNotEmpty => part.source.kind.index,
    PublishedLook(:final role) => role.kind.index,
    _ => skir.PresentationRole_kind.values.length,
  };
}

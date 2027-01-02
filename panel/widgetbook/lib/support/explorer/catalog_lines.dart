import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook_workspace/data/authoring/published_catalog.dart";

/// Which parts the explorer lists, and what its folders stand for.
enum CatalogOrder {
  everything("All", "Everything, by who adds it"),
  types("Types", "Only the types, by what they are a kind of"),
  layouts("Layouts", "Only the layouts, by where the panel uses them");

  const CatalogOrder(this.label, this.note);

  final String label;
  final String note;

  /// The folders around [part], outermost first, or null when it is not listed.
  List<String>? foldersOf(PublishedPart part) => switch ((this, part)) {
    (everything, _) => [part.source.title, part.kind],
    (types, PublishedTypePart()) || (layouts, PublishedLook()) => [part.kind],
    (types, PublishedLook()) || (layouts, PublishedTypePart()) => null,
  };
}

extension CatalogSourceTitle on CatalogSource {
  /// Its name as a person writes it, such as "Engine core".
  String get title => name.sentenceCase();
}

extension PublishedPartKind on PublishedPart {
  /// What it is among the parts that share its name: where the panel uses a
  /// layout, and what a type is a kind of.
  String get kind => switch (this) {
    PublishedLook(:final role) => role.title,
    PublishedTypePart(:final family) => family,
  };

  /// The icon of its type. Most types have none of their own, and then it is one
  /// for what sort of part it is.
  Widget get icon => switch (type?.display.icon.iconValue) {
    final icon? when icon != _plain => Icones.value(icon),
    _ => Icon(switch (this) {
      PublishedLook(:final role) => role.icon,
      PublishedTypePart(:final type) => switch (type
          ?.definition
          .representation) {
        skir.RepresentationTemplate_scalarWrapper() => Icons.short_text_rounded,
        skir.RepresentationTemplate_linkWrapper() => Icons.link_rounded,
        skir.RepresentationTemplate_sequenceWrapper() =>
          Icons.format_list_bulleted_rounded,
        skir.RepresentationTemplate_mappingWrapper() =>
          Icons.table_rows_rounded,
        skir.RepresentationTemplate_recordWrapper(:final value)
            when value.form != skir.RecordForm.concrete =>
          Icons.account_tree_rounded,
        _ => Icons.data_object_rounded,
      },
    }),
  };

  /// What the API gives a type that names no icon.
  static final _plain = skir.Icon.wrapIconify("material-symbols:category")
      .iconValue;
}

extension PresentationRoleWords on skir.PresentationRole {
  /// Where the panel uses a layout for it, in the words of someone who uses the
  /// panel.
  String get title => switch (this) {
    skir.PresentationRole.workspace => "Page layout",
    skir.PresentationRole.navigator => "Sidebar list",
    skir.PresentationRole.inspector => "Inspector",
    skir.PresentationRole.item => "Card on a page",
    skir.PresentationRole.itemEditor => "Card while writing",
    skir.PresentationRole.referencePreview => "Link preview",
    skir.PresentationRole.referencePickerResult => "Result in a link picker",
    skir.PresentationRole.resourceSearchResult => "Result in search",
    skir.PresentationRole.about => "About card",
    skir.PresentationRole.xray => "X-ray",
    _ => "Somewhere else",
  };

  IconData get icon => switch (this) {
    skir.PresentationRole.workspace => Icons.web_asset_rounded,
    skir.PresentationRole.navigator => Icons.view_sidebar_rounded,
    skir.PresentationRole.inspector => Icons.tune_rounded,
    skir.PresentationRole.item => Icons.crop_landscape_rounded,
    skir.PresentationRole.itemEditor => Icons.edit_rounded,
    skir.PresentationRole.referencePreview => Icons.link_rounded,
    skir.PresentationRole.referencePickerResult => Icons.add_link_rounded,
    skir.PresentationRole.resourceSearchResult => Icons.manage_search_rounded,
    skir.PresentationRole.about => Icons.info_outline_rounded,
    skir.PresentationRole.xray => Icons.center_focus_strong_rounded,
    _ => Icons.dashboard_rounded,
  };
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

  /// The key of the folder it is in, or null for one that a search found.
  final String? folder;

  @override
  String get key => part.key;
}

/// The lines of the list over [parts]. Folders are closed unless [open] holds
/// their key.
List<CatalogLine> catalogLines(
  Iterable<PublishedPart> parts, {
  required CatalogOrder order,
  required Set<String> open,
}) {
  final root = _Folder(const []);
  for (final part in parts) {
    final folders = order.foldersOf(part);
    if (folders == null) continue;
    var folder = root;
    for (final name in folders) {
      folder = (folder.folders[name] ??= _Folder([...folder.path, name], part))
        ..count += 1;
    }
    folder.parts.add(part);
  }

  final lines = <CatalogLine>[];
  void list(_Folder folder, int depth) {
    for (final inner in folder.inOrder) {
      final key = CatalogFolderLine.keyOf(inner.path);
      lines.add(
        CatalogFolderLine(
          depth: depth,
          path: inner.path,
          count: inner.count,
          open: open.contains(key),
        ),
      );
      if (open.contains(key)) list(inner, depth + 1);
    }
    final key = CatalogFolderLine.keyOf(folder.path);
    for (final part in folder.parts.sortedBy((it) => it.name.toLowerCase())) {
      lines.add(CatalogPartLine(depth: depth, part: part, folder: key));
    }
  }

  list(root, 0);
  return lines;
}

/// The [parts] that hold all of [words], the best match first.
List<CatalogPartLine> partsFound(Iterable<PublishedPart> parts, String words) {
  final wanted = words.toLowerCase().split(RegExp(r"\s+"))
    ..removeWhere((word) => word.isEmpty);
  final found = [
    for (final part in parts)
      if (_matchOf(part, wanted) case final match?) (part, match),
  ];
  // Of two that match as well, one that can be shown comes first.
  (int, int, String, int) rank((PublishedPart, _Match) it) => (
    it.$2.index,
    it.$1.example is UnseenPart ? 1 : 0,
    it.$1.name.toLowerCase(),
    it.$1._place,
  );
  final inOrder = found.sortedByCompare(rank, (one, other) {
    if (one.$1 != other.$1) return one.$1.compareTo(other.$1);
    if (one.$2 != other.$2) return one.$2.compareTo(other.$2);
    if (one.$3 != other.$3) return one.$3.compareTo(other.$3);
    return one.$4.compareTo(other.$4);
  });
  return [
    for (final (part, _) in inOrder)
      CatalogPartLine(depth: 0, part: part, folder: null),
  ];
}

extension on PublishedPart {
  /// Where its kind stands among the others: the places in which the panel draws
  /// something, in the order of the catalog, and then the types.
  int get _place => switch (this) {
    PublishedLook(:final role) => role.kind.index,
    PublishedTypePart() => skir.PresentationRole_kind.values.length,
  };
}

/// Where the words a person looks for are, best first.
enum _Match { wholeName, name, nameAndKind, elsewhere }

/// Where [part] holds all of [words], or null when it does not.
_Match? _matchOf(PublishedPart part, List<String> words) {
  final name = part.name.toLowerCase();
  if (name == words.join(" ")) return _Match.wholeName;
  if (words.every(name.contains)) return _Match.name;
  final kind = "$name ${part.kind.toLowerCase()}";
  if (words.every(kind.contains)) return _Match.nameAndKind;
  final text = "$kind ${part.source.title} ${part.about}".toLowerCase();
  return words.every(text.contains) ? _Match.elsewhere : null;
}

final class _Folder {
  _Folder(this.path, [this.first]);

  final List<String> path;
  final folders = <String, _Folder>{};
  final parts = <PublishedPart>[];

  /// How many parts it holds, also in the folders in it.
  int count = 0;

  /// The part it was made for, which tells what sort of folder it is.
  final PublishedPart? first;

  /// The Realm comes first, then the engine and its extensions. In them the
  /// places in which the panel draws something, in the order of the catalog, and
  /// then the families by name.
  List<_Folder> get inOrder => folders.values.sortedByCompare(
    (it) => (_rank(it), it.path.last.toLowerCase()),
    (one, other) => one.$1 != other.$1
        ? one.$1.compareTo(other.$1)
        : one.$2.compareTo(other.$2),
  );

  static int _rank(_Folder folder) => switch (folder.first) {
    // Folders in it, so it is a source.
    final part? when folder.folders.isNotEmpty => part.source.kind.index,
    final part? => part._place,
    null => skir.PresentationRole_kind.values.length,
  };
}

import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "resource_outline.g.dart";

/// What a navigator says about its tree: the members of [owner], put in folders
/// by the path each of them holds at [folder].
@immutable
final class OutlineShape {
  const OutlineShape({
    required this.owner,
    required this.folder,
    required this.startsOpen,
  });

  /// The owning link list, whose order is the order of the tree.
  final skir.ValueLocation owner;
  final skir.ValuePath folder;

  /// Whether folders are open until a person closes them.
  final bool startsOpen;

  /// The shape the navigator of [resource] declares in [document], or null when
  /// it is not a tree of all owned members in their own order.
  static OutlineShape? of(
    AuthoringDocument document,
    skir.ResourceId resource,
  ) {
    final record = document.resource(resource);
    if (record == null) return null;
    final selected = document.catalog.selectPresentation(
      record.configuration,
      skir.PresentationRole.navigator,
    );
    if (selected is! SelectedEditorPresentation) return null;
    final resources = selected.material.layout.onlyResources;
    if (resources == null ||
        resources.order != null ||
        resources.onlyWithWorkspace) {
      return null;
    }
    final layout = resources.layout;
    if (layout is! skir.ResourcesLayout_treeWrapper) return null;
    final path = resources.control.binding.path;
    final owned = document.catalog.owningFieldAt(record.configuration, path);
    if (owned == null) return null;
    return OutlineShape(
      owner: skir.ValueLocation(resource: resource, path: path),
      folder: layout.value.path,
      startsOpen: layout.value.initiallyExpanded,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is OutlineShape &&
      other.owner == owner &&
      other.folder == folder &&
      other.startsOpen == startsOpen;

  @override
  int get hashCode => Object.hash(owner, folder, startsOpen);
}

extension OnlyResources on skir.PresentationNode {
  /// The one collection of resources this shows, or null when it shows
  /// anything else as well. A definition puts even a single element in a column
  /// of its own.
  skir.ResourcesElement? get onlyResources => switch (element) {
    skir.PresentationElement_resourcesWrapper(:final value) => value,
    skir.PresentationElement_childrenWrapper(
      value: skir.ChildrenElement_columnWrapper(:final value),
    )
        when value.children.length == 1 =>
      switch (value.children.single) {
        skir.AxisChild_fixedWrapper(:final value) => value.onlyResources,
        skir.AxisChild_flexibleWrapper(:final value) =>
          value.child.onlyResources,
        _ => null,
      },
    _ => null,
  };
}

/// The tree [resource] declares, or null when it lists its members otherwise.
/// Depends only on its type and the catalog, so an edit leaves it alone.
@riverpod
OutlineShape? outlineShape(
  Ref ref,
  AuthoringScope scope,
  skir.ResourceId resource,
) => ref.watch(
  workingAuthoringDocumentProvider(scope).select(
    (document) => switch (document.value) {
      final value? => OutlineShape.of(value, resource),
      null => null,
    },
  ),
);

/// One line of a [ResourceOutline].
sealed class OutlineItem {
  OutlineItem(this.parent);

  /// The folder around it, or null for the outline itself.
  final OutlineFolder? parent;

  /// Tells it apart from every other item, also after a change.
  Object get key;

  /// The name as it is written, which is what a person edits and what a path
  /// is made of.
  String get written;

  /// The name as people read it.
  String get name;

  /// Every member in it, or itself.
  Iterable<OutlineMember> get members;

  /// How many folders are around it.
  late final int depth = switch (parent) {
    null => -1,
    final parent => parent.depth + 1,
  };

  /// The folders around it, the outermost first.
  List<OutlineFolder> get folders => [
    if (parent case final parent? when parent.parent != null) ...[
      ...parent.folders,
      parent,
    ],
  ];
}

/// Exists only through the members in it, as a chapter of a Book does.
final class OutlineFolder extends OutlineItem {
  OutlineFolder(super.parent, this.path, this.written);

  final String path;
  @override
  final String written;
  @override
  String get name => written.readable;

  /// Folders and members, in the order of the tree.
  final items = <OutlineItem>[];

  @override
  String get key => path;

  @override
  Iterable<OutlineMember> get members sync* {
    for (final item in items) {
      yield* item.members;
    }
  }
}

final class OutlineMember extends OutlineItem {
  OutlineMember(super.parent, this.id, this.item, this._look);

  final skir.ResourceId id;

  /// Its place in the owning list.
  final skir.ItemId item;
  final skir.ResourceAppearance Function() _look;

  /// Worked out for what a person sees or looks for, since a Book can hold
  /// thousands of pages.
  late final skir.ResourceAppearance look = _look();

  @override
  skir.ResourceId get key => id;
  @override
  String get written => look.label;
  @override
  String get name => look.name;
  @override
  Iterable<OutlineMember> get members => [this];
}

/// Where something lands: in the folder at [folder], before [before] or else
/// after everything in it.
@immutable
final class OutlineSpot {
  const OutlineSpot(this.folder, {this.before});

  final String folder;
  final OutlineItem? before;

  @override
  bool operator ==(Object other) =>
      other is OutlineSpot &&
      other.folder == folder &&
      other.before?.key == before?.key;

  @override
  int get hashCode => Object.hash(folder, before?.key);
}

/// What moving or renaming changes: the folder of members and their places in
/// the owning list.
@immutable
final class OutlineChange {
  const OutlineChange({required this.folders, this.places = const []});

  final Map<skir.ResourceId, String> folders;
  final List<({skir.ItemId item, skir.ItemId? after})> places;

  bool get isEmpty => folders.isEmpty && places.isEmpty;
}

/// The members of one resource as the tree a person reads and arranges, such
/// as the pages of a Book in their chapters.
///
/// A folder stands where its first member stands in the list, so folders and
/// members keep the order a person gave them without a list of their own.
final class ResourceOutline {
  ResourceOutline._(this.shape, this.root, this.byId, this.byPath, this._list);

  factory ResourceOutline.of(AuthoringDocument document, OutlineShape shape) {
    final root = OutlineFolder(null, "", "");
    final byId = <skir.ResourceId, OutlineMember>{};
    final byPath = <String, OutlineFolder>{"": root};
    OutlineFolder folderAt(String path) => byPath[path] ??= () {
      final cut = path.lastIndexOf(".");
      final parent = folderAt(cut < 0 ? "" : path.substring(0, cut));
      final folder = OutlineFolder(parent, path, path.substring(cut + 1));
      parent.items.add(folder);
      return folder;
    }();

    final list = document.answer(
      (#outlined, shape.owner),
      (it) =>
          switch (it.resource(shape.owner.resource)?.readAt(shape.owner.path)) {
            PortablePathValue(:final value) => value.authoredItems,
            _ => null,
          },
    );
    for (final item in list ?? const <skir.ListItem>[]) {
      final id = item.value.authoredLink?.target.resource;
      if (id == null ||
          !document.entries.containsKey(id) ||
          byId.containsKey(id)) {
        continue;
      }
      final path = joinOutlinePath(
        (document.textAt(id, shape.folder) ?? "").split("."),
      );
      final folder = folderAt(path);
      final member = OutlineMember(
        folder,
        id,
        item.id,
        () => document._lookOf(id),
      );
      byId[id] = member;
      folder.items.add(member);
    }
    return ResourceOutline._(shape, root, byId, byPath, byId.values.toList());
  }

  final OutlineShape shape;

  /// Holds everything and is no line itself.
  final OutlineFolder root;
  final Map<skir.ResourceId, OutlineMember> byId;
  final Map<String, OutlineFolder> byPath;

  /// The members in the order of the owning list.
  final List<OutlineMember> _list;

  bool get isEmpty => byId.isEmpty;

  /// The most folders around any line, which decides how far a level goes in.
  late final int deepest = [
    0,
    for (final folder in byPath.values) folder.depth + 1,
  ].max;

  /// The lines a person sees, with the folders in [open].
  List<OutlineItem> lines(bool Function(OutlineFolder folder) open) {
    final lines = <OutlineItem>[];
    void add(OutlineFolder folder) {
      for (final item in folder.items) {
        lines.add(item);
        if (item is OutlineFolder && open(item)) add(item);
      }
    }

    add(root);
    return lines;
  }

  /// The lines whose name holds every word of [query], with the folders around
  /// them. A folder that is found shows all that is in it.
  List<OutlineItem> found(String query) {
    final words = outlineWords(query);
    final lines = <OutlineItem>[];
    bool holds(String name) {
      final lower = name.toLowerCase();
      return words.every(lower.contains);
    }

    void add(OutlineFolder folder, {required bool all}) {
      for (final item in folder.items) {
        final hit = all || holds(item.name) || holds(item.written);
        final at = lines.length;
        lines.add(item);
        if (item is OutlineFolder) add(item, all: hit);
        if (!hit && lines.length == at + 1) lines.removeLast();
      }
    }

    add(root, all: words.isEmpty);
    return lines;
  }

  /// The items of [items] that are not inside another one of them, in the order
  /// of the tree.
  List<OutlineItem> outermost(Iterable<OutlineItem> items) {
    final keys = {for (final item in items) item.key};
    return [
      for (final item in lines((_) => true))
        if (keys.contains(item.key) &&
            !item.folders.any((folder) => keys.contains(folder.key)))
          item,
    ];
  }

  /// Puts [items] at [spot], or returns null when that changes nothing or would
  /// put a folder inside itself. What a person did not move keeps its order.
  OutlineChange? move(Iterable<OutlineItem> items, OutlineSpot spot) {
    final moving = outermost(items);
    for (final item in moving) {
      if (item is OutlineFolder &&
          (spot.folder == item.path ||
              spot.folder.startsWith("${item.path}."))) {
        return null;
      }
    }
    final gone = {for (final item in moving) ...item.members};
    if (gone.isEmpty) return null;

    // Where a folder loses its first member, the next one takes that place, or
    // the folder itself would go elsewhere.
    final list = <OutlineMember>[];
    final kept = {
      for (final member in _list)
        if (!gone.contains(member)) member,
    };
    for (final member in _list) {
      if (kept.remove(member)) {
        list.add(member);
        continue;
      }
      if (!gone.contains(member)) continue;
      final emptied = member.folders.firstWhereOrNull(
        (folder) => _firstIn(folder) == member,
      );
      final next = emptied == null
          ? null
          : kept.firstWhereOrNull((other) => other.folders.contains(emptied));
      if (next != null && kept.remove(next)) list.add(next);
    }

    var before = spot.before;
    if (before != null && before.members.every(gone.contains)) {
      // It stands before something that moves along, so before what follows.
      final siblings = byPath[spot.folder]?.items ?? const <OutlineItem>[];
      before = siblings
          .skip(siblings.indexOf(before) + 1)
          .firstWhereOrNull((item) => !item.members.every(gone.contains));
    }
    final places = before?.members.toSet();
    final at = places == null ? -1 : list.indexWhere(places.contains);
    final folders = <skir.ResourceId, String>{};
    final landing = <OutlineMember>[];
    for (final item in moving) {
      for (final member in item.members) {
        landing.add(member);
        final path = switch (item) {
          OutlineMember() => spot.folder,
          OutlineFolder() => joinOutlinePath([
            spot.folder,
            item.written,
            member.parent!.path.substring(item.path.length),
          ]),
        };
        if (path != member.parent!.path) folders[member.id] = path;
      }
    }
    list.insertAll(at < 0 ? list.length : at, landing);
    final change = OutlineChange(folders: folders, places: _places(list));
    return change.isEmpty ? null : change;
  }

  /// Calls [folder] by [name], which puts it together with a folder beside it
  /// that is called the same.
  OutlineChange? rename(OutlineFolder folder, String name) {
    final path = joinOutlinePath([folder.parent!.path, name]);
    if (path == folder.path || !isOutlineName(name)) return null;
    return OutlineChange(
      folders: {
        for (final member in folder.members)
          member.id:
              "$path${member.parent!.path.substring(folder.path.length)}",
      },
    );
  }

  OutlineMember? _firstIn(OutlineFolder folder) =>
      _list.firstWhereOrNull((member) => member.folders.contains(folder));

  /// The fewest moves that bring the owning list in the order of [wanted].
  List<({skir.ItemId item, skir.ItemId? after})> _places(
    List<OutlineMember> wanted,
  ) {
    final stays = _longestInOrder([
      for (final member in wanted) _index[member.id]!,
    ]);
    return [
      for (final (at, member) in wanted.indexed)
        if (!stays.contains(at))
          (item: member.item, after: at == 0 ? null : wanted[at - 1].item),
    ];
  }

  late final _index = {
    for (final (index, member) in _list.indexed) member.id: index,
  };
}

/// The positions of the longest rising row in [numbers].
Set<int> _longestInOrder(List<int> numbers) {
  final ends = <int>[];
  final before = List<int?>.filled(numbers.length, null);
  for (final (at, number) in numbers.indexed) {
    var low = 0;
    var high = ends.length;
    while (low < high) {
      final middle = (low + high) >> 1;
      numbers[ends[middle]] < number ? low = middle + 1 : high = middle;
    }
    if (low > 0) before[at] = ends[low - 1];
    low == ends.length ? ends.add(at) : ends[low] = at;
  }
  final row = <int>{};
  for (var at = ends.lastOrNull; at != null; at = before[at]) {
    row.add(at);
  }
  return row;
}

/// The words of a filter, which all have to be in a name.
List<String> outlineWords(String query) => [
  for (final word in query.toLowerCase().split(RegExp(r"\s+")))
    if (word.isNotEmpty) word,
];

/// Whether a folder can be called [name]: a dot would start another folder.
bool isOutlineName(String name) =>
    name.trim().isNotEmpty && !name.contains(".");

String joinOutlinePath(Iterable<String> parts) => parts
    .expand((part) => part.split("."))
    .where((part) => part.isNotEmpty)
    .join(".");

/// The looks of records that did not change. A tree of thousands of members is
/// read again after every edit, of which one touches one or two.
final _looks =
    Expando<({CheckedEditorCatalog catalog, skir.ResourceAppearance look})>();

extension on AuthoringDocument {
  skir.ResourceAppearance _lookOf(skir.ResourceId id) =>
      answer((#outlineLook, id), (it) => it._keptLookOf(it.resource(id)!));

  skir.ResourceAppearance _keptLookOf(skir.AuthoringRecord record) {
    final known = _looks[record];
    if (known != null && identical(known.catalog, catalog)) return known.look;
    final look = catalog.appearanceOf(record);
    _looks[record] = (catalog: catalog, look: look);
    return look;
  }
}

extension ResourceNamePath on AuthoringDocument {
  /// The text field [resource] takes its name from, or null when its display
  /// makes the name from something a person cannot type.
  skir.ValuePath? namePathOf(skir.ResourceId resource) {
    final record = this.resource(resource);
    if (record == null) return null;
    final label = catalog.displayFormulasFor(record.configuration)?.label;
    return label == null
        ? null
        : _inputsOf(label).firstWhereOrNull(
            (path) =>
                path.segments.isNotEmpty && textAt(resource, path) != null,
          );
  }
}

Iterable<skir.ValuePath> _inputsOf(skir.ExpressionNode node) sync* {
  switch (node) {
    case skir.ExpressionNode_inputWrapper(:final value):
      if (value.binding == configuredValueBindingId) yield value.path;
    case skir.ExpressionNode_boundPathWrapper(:final value):
      if (value.input.binding == configuredValueBindingId) {
        yield value.input.path;
      }
    case skir.ExpressionNode_orElseWrapper(:final value):
      yield* _inputsOf(value.value);
      yield* _inputsOf(value.fallback);
    case skir.ExpressionNode_conditionalWrapper(:final value):
      yield* _inputsOf(value.then);
      yield* _inputsOf(value.otherwise);
    case skir.ExpressionNode_callWrapper(:final value):
      for (final argument in value.arguments) {
        yield* _inputsOf(argument);
      }
    default:
  }
}

extension OutlineEditing on RealmEditing {
  /// Saves [change] of the tree [outline] as one step a person can undo.
  EditStageResult arrange(
    ResourceOutline outline,
    OutlineChange change, {
    required String label,
  }) => edit(
    label: label,
    apply: (edit) {
      void check(PortablePathResult<skir.AuthoringRecord> result) {
        if (result case PortablePathUnavailable(:final message)) {
          throw StateError(message);
        }
      }

      for (final MapEntry(key: member, value: path) in change.folders.entries) {
        check(
          edit.setPayload(
            skir.ValueLocation(resource: member, path: outline.shape.folder),
            skir.DataValue.wrapStringValue(path),
          ),
        );
      }
      for (final place in change.places) {
        check(edit.move(outline.shape.owner, place.item, place.after));
      }
    },
  );

  /// Calls [resource] by [name].
  EditStageResult renameResource(skir.ResourceId resource, String name) {
    final path = document.namePathOf(resource);
    if (path == null) {
      return const EditStageResult.rejected("This has no name to change", null);
    }
    return edit(
      label: "Rename",
      apply: (edit) {
        final result = edit.setPayload(
          skir.ValueLocation(resource: resource, path: path),
          skir.DataValue.wrapStringValue(name),
        );
        if (result case PortablePathUnavailable(:final message)) {
          throw StateError(message);
        }
      },
    );
  }
}

/// Where a resource lies, in the words of the navigators around it.
extension OutlinePlaces on AuthoringDocument {
  /// The names of the folders [member] lies in below [owner], such as the
  /// chapters of a page.
  List<String> foldersOf(skir.ResourceId member, skir.ResourceId owner) {
    final shape = answer((
      #outlineShape,
      owner,
    ), (it) => OutlineShape.of(it, owner));
    final path = shape == null ? null : textAt(member, shape.folder);
    return [
      for (final folder in (path ?? "").split("."))
        if (folder.isNotEmpty) folder.readable,
    ];
  }

  /// The names of everything [resource] lies in, outermost first, with the
  /// folders in between. What the whole Realm lies in tells nobody anything.
  List<String> placeOf(skir.ResourceId resource) {
    final names = <String>[];
    var within = resource;
    for (final owner in relations.ownerPath(resource).owners) {
      final record = this.resource(owner);
      if (record == null ||
          catalog.isRealmRoot(record.configuration) ||
          catalog.isRealmSection(record.configuration)) {
        break;
      }
      names.insertAll(0, [
        catalog.appearanceOf(record).name,
        ...foldersOf(within, owner),
      ]);
      within = owner;
    }
    return names;
  }
}

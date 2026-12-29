import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// Putting an entry on a link of a chain makes two links of it: the old one
/// then leads to the entry and keeps its condition, and a new one from the
/// entry fills in what the old one did for where the chain went before.
extension PutOnLinkFacts on AuthoringDocument {
  /// Where a link from [entry] is added when it is put on another link: the
  /// first list of chain links its type declares, which is the one it goes on
  /// through when nothing stops it. Null when it has none.
  skir.ValueLocation? waysFrom(skir.ResourceId entry) {
    final record = resource(entry);
    if (record == null) return null;
    return [
      for (final field in catalog.fields(record.configuration))
        skir.ValueLocation(
          resource: entry,
          path: editorRootPath.field(field.template.key),
        ),
    ].firstWhereOrNull(isChainList);
  }

  /// Whether the items of the list at [list] are links of a chain, which can
  /// have a condition and fill in what their target asks for.
  bool isChainList(skir.ValueLocation list) {
    final items = linkItemsAt(list);
    final type = items?.record;
    if (items == null || type == null) return false;
    final holder = items.link.segments;
    final link = holder.length == 1
        ? type.definition
        : catalog
              .namedUse(
                catalog.valueTypeAt(
                  type,
                  skir.ValuePath(segments: holder.take(holder.length - 1)),
                ),
              )
              ?.definition;
    return catalog.snapshot.chainInputs.links.any(
      (known) => known.definition == link,
    );
  }

  /// Whether a chain can go on from [entry].
  bool leadsFrom(skir.ResourceId entry) => waysFrom(entry) != null;

  /// Whether [entry] can go on the link at [link] with a new link like it.
  bool takesOver(skir.ValueLocation link, skir.ResourceId entry) =>
      whyNotOnLink(entry, link) == null &&
      linkItemsAt(waysFrom(entry)!)?.record ==
          linkItemsAt(waysFrom(link.resource)!)?.record;

  /// Why [entry] cannot be put on the link at [link], or null when it can.
  String? whyNotOnLink(skir.ResourceId entry, skir.ValueLocation link) {
    final stored = storedLink(link);
    if (stored == null || chainRecordOf(link) == null) {
      return "This is no link of a chain";
    }
    if (entry == stored.source || entry == stored.target) {
      return "Already an end of this link";
    }
    if (storedLinksTo(stored.target).any((other) => other.source == entry)) {
      return "Already goes on to ${nameOf(stored.target)}";
    }
    final ways = waysFrom(entry);
    if (ways == null || !canLinkAll(ways, [stored.target])) {
      return "Cannot go on to ${nameOf(stored.target)}";
    }
    return automaticLink(this, catalog, link, entry) == null
        ? "No link can lead to it"
        : null;
  }
}

extension PutOnLinkEdit on AuthoringEdit {
  /// Puts [entry] on the link of a chain at [link]. [item] is what a new link
  /// from the entry starts as.
  void putOnLink(
    skir.ValueLocation link,
    skir.ResourceId entry,
    PreparedLinkItem? item,
  ) {
    final before = toDocument();
    if (before.whyNotOnLink(entry, link) case final reason?) {
      throw StateError(reason);
    }
    final values = before.filledListOf(before.chainRecordOf(link)!)!;
    final [onward] = linkDropped(before.waysFrom(entry)!, [
      before.storedLink(link)!.target,
    ], item: item);
    final after = toDocument();
    _set(after.filledListOf(after.chainRecordOf(onward)!)!, switch (before.read(
      values,
    )) {
      PortablePathValue(:final value) => value.authoredPayload,
      PortablePathUnavailable(:final message) => throw StateError(message),
    });
    _set(values, skir.DataValue.createListValue(items: const []));
    final leading = automaticLink(this, after.catalog, link, entry)!;
    applyResolvedReference(
      resolveReference(
        catalog: after.catalog,
        plan: leading.plan,
        target: leading.target,
      ),
    );
  }

  void _set(skir.ValueLocation at, skir.DataValue payload) {
    if (setPayload(at, payload) case PortablePathUnavailable(:final message)) {
      throw StateError(message);
    }
  }
}

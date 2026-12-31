part of "authored_presentation_host.dart";

/// Resource projections for graph, timeline and page surfaces and their edits.
extension _AuthoredPresentationResources on AuthoredPresentationHost {
  PortableResourceProjection? _projectResource(
    skir.ResourceId resource, {
    required PortableInvocationContext context,
  }) {
    final observation = context.queries?.authored;
    final catalog = context.queries?.catalog;
    if (observation == null ||
        catalog == null ||
        context.catalogGeneration != observation.generation) {
      return null;
    }
    final record = observation.resource(resource);
    if (record == null) return null;
    _show(resource, record);
    return PortableResourceProjection(
      resource: resource,
      configuration: catalog.heldBy(resource, record.configuration),
      appearance: catalog.appearanceOf(record),
      value: _resourceRow(resource, record),
      diagnosticFallback: PortableDiagnosticFallback.resource,
      diagnostics: context.resourceDiagnostics(resource),
    );
  }

  PortableResourcesProjection _projectResources(
    skir.BindingRef source, {
    required PortableInvocationContext context,
    List<skir.ResourceId> arrivals = const [],
  }) {
    final location = this.location(source, context: context);
    if (location == null) {
      return PortableResourcesProjection(
        members: [],
        edges: [],
        timeline: {},
        problem: "The resources binding is unavailable",
      );
    }
    final relations = {
      for (final relation in authored.catalog.snapshot.relations)
        relation.id: relation,
    };
    final items = switch (authored
        .resource(location.resource)
        ?.readAt(location.path)) {
      PortablePathValue(:final value) => value.authoredItems,
      _ => null,
    };
    final positions = {
      for (final (index, item) in (items ?? const <skir.ListItem>[]).indexed)
        item.id: index,
    };
    int position(skir.ValuePath path) =>
        switch (path.segments.elementAtOrNull(location.path.segments.length)) {
          skir.PathSegment_itemWrapper(:final value) =>
            positions[value.id] ?? positions.length,
          _ => positions.length,
        };
    final members = <(int, PortableResourceMember)>[];
    for (final link in authored.links) {
      final first =
          link.first == location.resource &&
          (link.firstLocation?.isAtOrBelow(location.path) ?? false);
      final second =
          link.second == location.resource &&
          (link.secondLocation?.isAtOrBelow(location.path) ?? false);
      if (!first && !second) continue;
      final relation = relations[link.contract];
      final endpoint = first ? relation?.first.id : relation?.second.id;
      final relative = first ? link.firstLocation : link.secondLocation;
      final opposite = first ? link.secondLocation : link.firstLocation;
      if (endpoint == null || relative == null) continue;
      final target = first ? link.second : link.first;
      final resource = projectResource(target, context: context);
      final record = authored.resource(target);
      if (resource == null || record == null) continue;
      final linkTarget = skir.LinkTarget(
        resource: target,
        opposite: opposite,
        inlet: link.inlet,
      );
      final value = switch (authored
          .resource(location.resource)
          ?.readAt(relative)) {
        PortablePathValue(:final value) when value.authoredLink != null =>
          value,
        _ => skir.DataValue.createLink(endpoint: endpoint, target: linkTarget),
      };
      members.add((
        position(relative),
        PortableResourceMember(
          resource: target,
          occurrence: skir.LinkOccurrence(
            id: skir.LinkOccurrenceId(
              endpoint: endpoint,
              location: skir.ValueLocation(
                resource: location.resource,
                path: relative,
              ),
            ),
            source: location.resource,
            target: linkTarget,
          ),
          link: value,
          resourceProjection: resource,
          graph: _graphPlacement(record),
          carries: authored.catalog.carries(record.configuration),
          authoringOnly: authored.catalog.isAuthoringOnly(record.configuration),
        ),
      ));
    }
    for (final arrival in arrivals) {
      final resource = projectResource(arrival, context: context);
      final record = authored.resource(arrival);
      if (resource == null ||
          record == null ||
          members.any((it) => it.$2.resource == arrival)) {
        continue;
      }
      final endpoint = skir.EndpointId.defaultInstance;
      final target = skir.LinkTarget(
        resource: arrival,
        opposite: null,
        inlet: null,
      );
      members.add((
        positions.length,
        PortableResourceMember(
          resource: arrival,
          occurrence: skir.LinkOccurrence(
            id: skir.LinkOccurrenceId(endpoint: endpoint, location: location),
            source: location.resource,
            target: target,
          ),
          link: skir.DataValue.createLink(endpoint: endpoint, target: target),
          resourceProjection: resource,
          graph: _graphPlacement(record),
        ),
      ));
    }
    final ordered = members.indexed.toList()
      ..sort((left, right) {
        final compared = left.$2.$1.compareTo(right.$2.$1);
        return compared != 0 ? compared : left.$1.compareTo(right.$1);
      });
    final memberList = [for (final (_, (_, member)) in ordered) member];
    if (authored.catalog.owningFieldAt(
          authored.resource(location.resource)!.configuration,
          location.path,
        ) !=
        null) {
      memberList
        ..addAll(_pointsOn(location.resource, context))
        ..addAll(_visitingUses(memberList, context));
    }
    final shown = _withFlow(memberList);
    final ids = shown.map((member) => member.resource).toSet();
    final edges = <PortableResourceEdge>[];
    // What a formula reads of another entry is no way to go, so it is no line.
    for (final link in authored.drawnLinks) {
      if (!ids.contains(link.first) || !ids.contains(link.second)) continue;
      final stored = switch ((link.firstLocation, link.secondLocation)) {
        (final path?, _) => skir.ValueLocation(
          resource: link.first,
          path: path,
        ),
        (_, final path?) => skir.ValueLocation(
          resource: link.second,
          path: path,
        ),
        _ => null,
      };
      if (stored == null) continue;
      final relation = relations[link.contract];
      final at = link.firstLocation;
      edges.add(
        PortableResourceEdge(
          source: link.first,
          target: link.second,
          link: stored,
          outlet: switch (at?.segments.firstOrNull) {
            skir.PathSegment_fieldWrapper(:final value) => value.name,
            _ => null,
          },
          at: at == null || relation == null
              ? null
              : skir.LinkOccurrence(
                  id: skir.LinkOccurrenceId(
                    endpoint: relation.first.id,
                    location: skir.ValueLocation(
                      resource: link.first,
                      path: at,
                    ),
                  ),
                  source: link.first,
                  target: skir.LinkTarget(
                    resource: link.second,
                    opposite: link.secondLocation,
                    inlet: link.inlet,
                  ),
                ),
          share: at == null ? null : _shareAt(link.first, at),
        ),
      );
    }
    final ownership = authored.relations;
    final timeline = <skir.ResourceId, List<PortableTimelineCueProjection>>{};
    for (final member in shown) {
      final visited = <skir.ResourceId>{member.resource};
      timeline[member.resource] = [
        for (final target in _ownedTimelineTargets(member.resource, ownership))
          ?_timelineCue(target, ids, visited, ownership, context),
      ];
    }
    return PortableResourcesProjection(
      members: shown,
      edges: edges,
      timeline: timeline,
      problem: switch ({
        for (final resource in {location.resource, ...ids})
          ...(ownership.resourceProblems[resource] ?? const <String>[]),
      }) {
        final problems when problems.isNotEmpty => problems.join("\n"),
        _ => null,
      },
    );
  }

  /// The part of the weights in its list that the item around the link at
  /// [link] has, or null where nothing weighs the links.
  double? _shareAt(skir.ResourceId resource, skir.ValuePath link) {
    if (link.segments.length < 3) return null;
    final list = switch (authored
        .resource(resource)
        ?.readAt(skir.ValuePath(segments: link.segments.take(1).toList()))) {
      PortablePathValue(:final value) => value.authoredItems,
      _ => null,
    };
    double weight(skir.ListItem item) => max(
      0,
      item.value.authoredField("weight")?.authoredInteger?.toDouble() ?? 0,
    );
    final all = [
      for (final item in list ?? const <skir.ListItem>[]) weight(item),
    ];
    final whole = all.sum;
    final own = list?.firstWhereOrNull(
      (item) =>
          link.segments.elementAt(1) ==
          skir.PathSegment.createItem(id: item.id),
    );
    return own == null || whole == 0 ? null : weight(own) / whole;
  }

  /// The inlets and outlets that are on [page].
  List<PortableResourceMember> _pointsOn(
    skir.ResourceId page,
    PortableInvocationContext context,
  ) {
    final point = authored.catalog.snapshot.reuse.point;
    final path = skir.ValuePath(
      segments: [skir.PathSegment.createField(name: point.field)],
    );
    return [
      for (final link in authored.links)
        if (link.first == page && link.secondLocation == path)
          ?_member(link.second, link, context)
        else if (link.second == page && link.firstLocation == path)
          ?_member(link.first, link, context),
    ].where((member) {
      final type = authored.resource(member.resource)!.configuration.definition;
      return authored.catalog.isNominalSubtype(type, point.definition);
    }).toList();
  }

  /// The uses of books on other pages that a link joins to one of [members],
  /// each beside what it is linked to.
  List<PortableResourceMember> _visitingUses(
    List<PortableResourceMember> members,
    PortableInvocationContext context,
  ) {
    final catalog = authored.catalog;
    final drawn = {
      for (final relation in catalog.snapshot.relations)
        if (relation.linksResources) relation.id,
    };
    final placed = {
      for (final member in members) member.resource: ?member.graph,
    };
    final here = {for (final member in members) member.resource};
    final visiting = <PortableResourceMember>[];
    for (final link in authored.links) {
      if (!drawn.contains(link.contract)) continue;
      final (use, beside, side) = here.contains(link.first)
          ? (link.second, link.first, 1)
          : (link.first, link.second, -1);
      final next = placed[beside];
      if (next == null || !here.contains(beside) || here.contains(use)) {
        continue;
      }
      if (!authored.isUse(use, catalog)) continue;
      final member = _member(use, link, context);
      if (member == null) continue;
      final size = member.graph ?? next;
      var spot = PortableGraphPlacement(
        x: side > 0 ? next.x + next.width + 2 : next.x - size.width - 2,
        y: next.y,
        width: size.width,
        height: size.height,
      );
      while (placed.values.any(spot.overlaps)) {
        spot = spot.copyWith(y: spot.y + 1);
      }
      placed[use] = spot;
      here.add(use);
      visiting.add(member.copyWith(graph: spot, visiting: true));
    }
    return visiting;
  }

  /// [resource] as a member because of [link], or null when it is not there.
  PortableResourceMember? _member(
    skir.ResourceId resource,
    skir.LinkProjection link,
    PortableInvocationContext context,
  ) {
    final projection = projectResource(resource, context: context);
    final record = authored.resource(resource);
    final relation = authored.catalog.snapshot.relations.firstWhereOrNull(
      (relation) => relation.id == link.contract,
    );
    final at = link.storedAt;
    if (projection == null || record == null) return null;
    if (relation == null || at == null) return null;
    final storedFirst = link.firstLocation != null;
    final endpoint = storedFirst ? relation.first.id : relation.second.id;
    final target = skir.LinkTarget(
      resource: storedFirst ? link.second : link.first,
      opposite: storedFirst ? link.secondLocation : null,
      inlet: link.inlet,
    );
    return PortableResourceMember(
      resource: resource,
      occurrence: skir.LinkOccurrence(
        id: skir.LinkOccurrenceId(endpoint: endpoint, location: at),
        source: at.resource,
        target: target,
      ),
      link: skir.DataValue.createLink(endpoint: endpoint, target: target),
      resourceProjection: projection,
      graph: _graphPlacement(record),
    );
  }

  PortablePresentationWriteResult _moveGraphNodes(
    List<PortableGraphPositionChange> changes, {
    required PortableInvocationContext context,
  }) => _pageEdit(context, "Move graph nodes", (operation) {
    for (final change in changes) {
      operation.moveGraphPlacement(change.resource, change.x, change.y);
    }
  });

  PortablePresentationWriteResult _resizeGraphNodes(
    List<PortableGraphSizeChange> changes, {
    required PortableInvocationContext context,
  }) => _pageEdit(context, "Resize graph nodes", (operation) {
    for (final change in changes) {
      operation.resizeGraphPlacement(
        change.resource,
        change.width,
        change.height,
      );
    }
  });

  PortablePresentationWriteResult _moveTimelineElements(
    List<PortableTimelineChange> changes, {
    required PortableInvocationContext context,
  }) => _pageEdit(context, "Move timeline elements", (operation) {
    for (final change in changes) {
      if (change.owner case final owner?) {
        operation.giveTo(owner, change.resource);
      }
      operation.moveTimelinePlacement(
        change.resource,
        change.startFrame,
        change.endFrame,
      );
    }
  });

  PortablePresentationWriteResult _pageEdit(
    PortableInvocationContext context,
    String label,
    void Function(AuthoringEdit operation) apply,
  ) {
    if (context.catalogGeneration != authored.generation) {
      return _reject("The editor catalog changed");
    }
    return _stage(label, apply, independent: true);
  }

  PortableGraphPlacement? _graphPlacement(skir.AuthoringRecord record) =>
      switch (record.placement(authored.catalog)) {
        ReadyPlacement(placement: final GraphPlacement value) =>
          PortableGraphPlacement(
            x: value.x,
            y: value.y,
            width: value.width,
            height: value.height,
          ),
        _ => null,
      };

  /// Resources owned by [source] that the timeline places: any owned resource
  /// with a timeline placement.
  Iterable<skir.ResourceId> _ownedTimelineTargets(
    skir.ResourceId source,
    AuthoringRelationIndex relations,
  ) sync* {
    if (authored.resource(source) == null) return;
    for (final target in relations.ownedBy(source)) {
      if (authored.resource(target) case final record?
          when _timelinePlacement(record) != null) {
        yield target;
      }
    }
  }

  PortableTimelinePlacement? _timelinePlacement(skir.AuthoringRecord record) =>
      switch (record.placement(authored.catalog)) {
        ReadyPlacement(placement: TimelineKeyframePlacement(:final frame)) =>
          PortableTimelineKeyframe(frame),
        ReadyPlacement(
          placement: TimelineSegmentPlacement(
            :final startFrame,
            :final endFrame,
          ),
        ) =>
          PortableTimelineSegment(startFrame, endFrame),
        _ => null,
      };

  /// Tells each of [members] apart by how the others can lead to it.
  List<PortableResourceMember> _withFlow(List<PortableResourceMember> members) {
    if (members.every((member) => member.graph == null)) return members;
    final outlets = <skir.TypeSelection, List<LinkOutletField>>{};
    for (final member in members) {
      outlets[member.resourceProjection.configuration] ??= authored
          .linkOutletsOf(member.resource);
    }
    // An event can follow on another entry like any other, so only the lines of
    // the page tell where something begins. What a formula reads draws none.
    final ids = {for (final member in members) member.resource};
    final lines = [
      for (final link in authored.drawnLinks)
        if (ids.contains(link.first) && ids.contains(link.second)) link,
    ];
    final leaves = {for (final line in lines) line.first};
    final follows = {for (final line in lines) line.second};
    ResourceFlow flowOf(PortableResourceMember member) {
      final ways = outlets[member.resourceProjection.configuration]!;
      if (ways.any((way) => way.weighs)) {
        return ResourceFlow.chooses;
      }
      return leaves.contains(member.resource) &&
              !follows.contains(member.resource)
          ? ResourceFlow.begins
          : ResourceFlow.goesOn;
    }

    return [
      for (final member in members)
        member.copyWith(
          flow: flowOf(member),
          exits: [
            for (final way in outlets[member.resourceProjection.configuration]!)
              way.name,
          ],
        ),
    ];
  }

  PortableTimelineCueProjection? _timelineCue(
    skir.ResourceId resource,
    Set<skir.ResourceId> direct,
    Set<skir.ResourceId> visited,
    AuthoringRelationIndex relations,
    PortableInvocationContext context,
  ) {
    if (direct.contains(resource) || !visited.add(resource)) return null;
    final record = authored.resource(resource);
    final projected = projectResource(resource, context: context);
    if (record == null || projected == null) return null;
    final placement = _timelinePlacement(record);
    if (placement == null) return null;
    final children = <PortableTimelineCueProjection>[];
    for (final target in _ownedTimelineTargets(resource, relations)) {
      final child = _timelineCue(target, direct, visited, relations, context);
      if (child != null) children.add(child);
    }
    return PortableTimelineCueProjection(
      resourceProjection: projected,
      kind: resourceKind(
        authored.catalog.typeSelectionName(record.configuration),
      ),
      placement: placement,
      children: children,
    );
  }

  skir.DataValue _resourceRow(
    skir.ResourceId resource,
    skir.AuthoringRecord record,
  ) {
    final payload = skir.DataValue.createRecord(
      fields: authored.fieldsViewedAs(resource, record, viewedUses),
    );
    final catalog = authored.catalog;
    return switch (catalog.completeUse(
      catalog.heldBy(resource, record.configuration),
    )) {
      final value? => skir.DataValue.createNamed(
        actualType: value,
        payload: payload,
      ),
      null => payload,
    };
  }
}

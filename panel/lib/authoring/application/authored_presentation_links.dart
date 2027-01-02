part of "authored_presentation_host.dart";

/// Link planning, connection and disconnection.
extension _AuthoredPresentationLinks on AuthoredPresentationHost {
  PortableLinkTargets? _openLinkTargets(
    skir.ValueLocation source,
    skir.PublishedCollection? collection,
  ) => switch ((edit, readCollection)) {
    (final binding?, final read?) => RealmLinkTargets(
      editing: binding.workspace,
      read: read,
      link: source,
      collection: collection,
    ),
    _ => null,
  };

  PortableLinkPlanResult _planLink(
    skir.ValueLocation source, {
    required Iterable<skir.ResourceId> targets,
    required PortableInvocationContext context,
  }) {
    if (context.catalogGeneration != authored.generation) {
      return const PortableLinkPlanUnavailable(
        "The Realm just changed. Close this and open it again.",
      );
    }
    return authored.linkPlans(
      catalog: authored.catalog,
      source: source,
      among: targets,
    );
  }

  Future<PortablePresentationWriteResult> _connectLink({
    required PortableLinkPlan plan,
    required PortableLinkTargetChoice target,
    required PortableLinkCounterpartRequest counterpart,
    required PortableInvocationContext context,
  }) async {
    final binding = edit;
    if (!enabled || readOnly || binding == null) {
      return _reject("This presentation is read only");
    }
    if (context.catalogGeneration != authored.generation) {
      return _reject("The editor catalog changed");
    }
    final result = await binding.prepare(
      label: "Change link",
      from: authored,
      apply: (operation) async {
        final link = plan.source.id.location;
        operation.expect(link);
        final start = await authored.startOfItemAround(link, prepareValue);
        final choice = await preparePortableLinkCounterpart(
          generation: operation.generation,
          counterpart: counterpart,
          prepareValue: prepareValue,
        );
        if (_disposed || !enabled || readOnly) {
          throw StateError("The presentation closed during preparation");
        }
        if (start != null) operation.insertItemAround(link, start);
        operation.applyResolvedReference(
          operation.resolveReference(
            catalog: authored.catalog,
            plan: plan,
            target: target,
            counterpart: choice,
            collection: switch (counterpart) {
              PortableCollectionCounterpart(:final containing) => containing,
              _ => null,
            },
          ),
        );
      },
    );
    return switch (result) {
      EditStageRejected(:final message) => _reject(message),
      _ => const PortablePresentationWriteApplied(),
    };
  }

  PortablePresentationWriteResult _disconnectLink(
    skir.LinkOccurrence occurrence, {
    required PortableInvocationContext context,
  }) {
    if (context.catalogGeneration != authored.generation) {
      return _reject("The editor catalog changed");
    }
    return _stage("Clear link", (operation) {
      operation.disconnect(occurrence);
    });
  }
}

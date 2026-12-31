import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// Something with a card of its own, and what runs inside it.
@immutable
final class ServicesCard {
  const ServicesCard(this.id, {this.parts = const []});

  final SelectableIdentifier id;
  final List<SelectableIdentifier> parts;
}

/// Why cards stand together.
enum ServicesGroupKind {
  /// The first card has a realm, and the others play its content.
  realm,

  /// Hosts that run nothing yet.
  idle,

  /// Programs that only connect.
  other,
}

@immutable
final class ServicesGroup {
  const ServicesGroup({
    required this.id,
    required this.kind,
    required this.cards,
  });

  final String id;
  final ServicesGroupKind kind;
  final List<ServicesCard> cards;
}

/// An engine and the card with the realm whose content it plays.
@immutable
final class ServicesLink {
  const ServicesLink({
    required this.engine,
    required this.host,
    required this.realm,
    required this.source,
  });

  final SelectableIdentifier engine;

  /// The card the engine is on.
  final SelectableIdentifier host;
  final SelectableIdentifier realm;

  /// The card the realm is on.
  final SelectableIdentifier source;
}

/// What belongs together in an organization.
///
/// Older services come first and the state of a service plays no part, so a new
/// one comes last in its group and nothing changes place when one goes offline.
@immutable
final class ServicesOverview {
  const ServicesOverview(this.groups, this.links);

  factory ServicesOverview.of(
    List<skir.Service> services,
    skir.OrganizationTopologySnapshot topology,
  ) {
    final created = {
      for (final service in services) service.serviceId: service.createdAt,
    };
    int byAge((skir.RecordId, String) a, (skir.RecordId, String) b) {
      final (left, right) = (created[a.$1], created[b.$1]);
      final age = left == null || right == null
          ? (left == null ? 1 : 0) - (right == null ? 1 : 0)
          : left.compareTo(right);
      return age != 0 ? age : a.$2.compareTo(b.$2);
    }

    final hosts = topology.hosts.sorted(
      (a, b) => byAge((a.serviceId, a.hostId.id), (b.serviceId, b.hostId.id)),
    );
    final realms = topology.realms.sortedBy((realm) => realm.realmId.id);
    final engines = topology.engines.sortedBy((engine) => engine.engineId.id);
    final known = {for (final host in hosts) host.hostId};

    // What lost its host still runs somewhere, so it keeps a card of its own.
    final cards = <ServicesCard>[
      for (final host in hosts)
        ServicesCard(
          ServiceHostIdentifier(host.hostId),
          parts: [
            for (final realm in realms)
              if (realm.ownerHost.id == host.hostId)
                RealmInstanceIdentifier(realm.realmId),
            for (final engine in engines)
              if (engine.ownerHost.id == host.hostId)
                EngineInstanceIdentifier(engine.engineId),
          ],
        ),
      for (final realm in realms)
        if (!known.contains(realm.ownerHost.id))
          ServicesCard(RealmInstanceIdentifier(realm.realmId)),
      for (final engine in engines)
        if (!known.contains(engine.ownerHost.id))
          ServicesCard(EngineInstanceIdentifier(engine.engineId)),
    ];
    final cardOf = <String, ServicesCard>{
      for (final card in cards) ...{
        card.id.id: card,
        for (final part in card.parts) part.id: card,
      },
    };

    final heads = {
      for (final realm in realms)
        cardOf[RealmInstanceIdentifier(realm.realmId).id]!,
    };
    final links = <ServicesLink>[];
    final homes = <ServicesCard, ServicesCard>{};
    for (final engine in engines) {
      final id = EngineInstanceIdentifier(engine.engineId);
      final host = cardOf[id.id]!;
      final realm = RealmInstanceIdentifier(engine.realm.realmId);
      final source = cardOf[realm.id];
      if (source == null || source == host) continue;
      links.add(
        ServicesLink(
          engine: id,
          host: host.id,
          realm: realm,
          source: source.id,
        ),
      );
      if (!heads.contains(host)) homes.putIfAbsent(host, () => source);
    }

    final hosted = {for (final host in topology.hosts) host.serviceId};
    final idle = [
      for (final card in cards)
        if (!heads.contains(card) && !homes.containsKey(card)) card,
    ];
    final others = services
        .where((service) => service.isCustom)
        .where((service) => !hosted.contains(service.serviceId))
        .sorted(
          (a, b) => byAge(
            (a.serviceId, a.serviceId.id),
            (b.serviceId, b.serviceId.id),
          ),
        );
    return ServicesOverview([
      for (final head in cards.where(heads.contains))
        ServicesGroup(
          id: head.id.id,
          kind: ServicesGroupKind.realm,
          cards: [
            head,
            for (final card in cards)
              if (homes[card] == head) card,
          ],
        ),
      if (idle.isNotEmpty)
        ServicesGroup(id: "idle", kind: ServicesGroupKind.idle, cards: idle),
      if (others.isNotEmpty)
        ServicesGroup(
          id: "other",
          kind: ServicesGroupKind.other,
          cards: [
            for (final service in others)
              ServicesCard(ServiceIdentifier(service.serviceId)),
          ],
        ),
    ], links);
  }

  final List<ServicesGroup> groups;
  final List<ServicesLink> links;
}

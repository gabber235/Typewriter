import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  final provider = skir.SearchProvider.createReported(type: reportedTestType);
  final arena = reportedRow("arena", servers: [reportedOn("Lobby")]);
  final gone = reportedRow(
    "arena",
    servers: [reportedOn("Lobby", says: skir.ServerFact.missing)],
    refusal: "Does not exist on Lobby.",
  );

  test("choosing a reported value writes it", () async {
    final scenario = SearchControlScenario(provider: provider);
    final binding = scenario.bind(reportedHost: FakeReportingServers([arena]));
    addTearDown(binding.dispose);
    addTearDown(binding.source.dispose);

    final result = await firstSearchResult(binding.source);
    expect(result.title, "arena");
    expect(
      await binding.choose(result),
      const PortableSearchSelectionResult.applied(added: true),
    );
    expect(scenario.host.written, arena.key);
  });

  test(
    "a value that a server lost since it was shown is not written",
    () async {
      final servers = FakeReportingServers([arena]);
      final scenario = SearchControlScenario(provider: provider);
      final binding = scenario.bind(reportedHost: servers);
      addTearDown(binding.dispose);
      addTearDown(binding.source.dispose);
      final result = await firstSearchResult(binding.source);

      servers.rows = [gone];
      expect(
        await binding.choose(result),
        const PortableSearchSelectionResult.rejected(
          "Does not exist on Lobby.",
        ),
      );
      servers.rows = [];
      expect(
        await binding.choose(result),
        const PortableSearchSelectionResult.rejected(
          "This can no longer be chosen here",
        ),
      );
      expect(scenario.host.written, isNull);
    },
  );

  test("a chosen value that a server lost can still be removed", () async {
    final servers = FakeReportingServers([arena]);
    final scenario = SearchControlScenario(provider: provider, multiple: true);
    final binding = scenario.bind(reportedHost: servers);
    addTearDown(binding.dispose);
    addTearDown(binding.source.dispose);
    final result = await firstSearchResult(binding.source);
    await binding.choose(result);

    servers.rows = [gone];
    expect(
      await binding.choose(result),
      const PortableSearchSelectionResult.applied(added: false),
    );
  });

  test("the search tells why values can be absent", () async {
    final binding = SearchControlScenario(provider: provider).bind(
      reportedHost: FakeReportingServers(
        [],
        guidance: "Survival never reported.",
      ),
    );
    addTearDown(binding.dispose);
    addTearDown(binding.source.dispose);
    final ready = binding.source.snapshots.firstWhere(
      (snapshot) => snapshot.guidance.isNotEmpty,
    );
    binding.source.initialize(SearchQueryContext.empty);

    expect((await ready).guidance.map((guidance) => guidance.title), [
      "Survival never reported.",
    ]);
  });

  test("a host that cannot ask the servers says so", () async {
    final binding = SearchControlScenario(provider: provider).bind();
    addTearDown(binding.dispose);
    addTearDown(binding.source.dispose);
    final failed = binding.source.snapshots.firstWhere(
      (snapshot) => snapshot.errorSummaries.isNotEmpty,
    );
    binding.source.initialize(SearchQueryContext.empty);

    expect(
      (await failed).errorSummaries.single.message,
      "What the servers have cannot be read here",
    );
  });
}

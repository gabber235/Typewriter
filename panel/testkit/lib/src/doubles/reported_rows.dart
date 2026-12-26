import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/src/shared/editors/catalog_fixture.dart";

/// The text value [label] as [servers] report it.
skir.ReportedRow reportedRow(
  String label, {
  List<skir.ReportedOnServer> servers = const [],
  String? refusal,
}) => skir.ReportedRow(
  key: skir.DataValue.wrapStringValue(label),
  label: label,
  servers: servers,
  refusal: refusal,
);

/// What the server called [name] says about a value: that it has it, described
/// by [detail], unless it [says] something else.
skir.ReportedOnServer reportedOn(
  String name, {
  skir.ServerFact? says,
  bool connected = true,
  String? detail,
}) => skir.ReportedOnServer(
  answer: skir.ServerAnswer(
    engine: "engine:$name",
    name: name,
    says: says ?? skir.ServerFact.wrapFacts(skir.DataValue.unfilled),
  ),
  connected: connected,
  detail: detail,
);

/// The type whose values the servers report in tests.
final reportedTestType = testTypeId("reported");

/// Game servers without a Realm in between. A search finds at once the [rows]
/// whose label holds its text, in their given order.
final class FakeReportingServers implements PortableReportedRowsHost {
  FakeReportingServers(this.rows, {this.guidance});

  /// What the next search or confirmation answers with.
  List<skir.ReportedRow> rows;

  final String? guidance;

  @override
  PortableReportedRows openReportedRows(skir.TypeDefinitionId type) =>
      _FakeReportedRows(this);
}

final class _FakeReportedRows extends ChangeNotifier
    implements PortableReportedRows {
  _FakeReportedRows(this._servers);

  final FakeReportingServers _servers;
  Map<skir.DataValue, skir.ReportedRow> _found = const {};

  @override
  SearchRanges<skir.DataValue> ranges = _nothingFound;

  @override
  String? get guidance => _servers.guidance;

  @override
  void search(String text) {
    _found = {
      for (final row in _servers.rows)
        if (row.label.contains(text)) row.key: row,
    };
    ranges = _nothingFound.withRange(
      0,
      _found.keys.toList(),
      total: _found.length,
    );
    notifyListeners();
  }

  @override
  skir.ReportedRow? rowOf(skir.DataValue value) => _found[value];

  @override
  Future<skir.ReportedRow?> confirm(skir.DataValue value) async =>
      _servers.rows.where((row) => row.key == value).firstOrNull;

  @override
  void cancel() {}

  @override
  void demand(SearchDemand demand) {}

  @override
  bool get reading => false;

  @override
  bool get orderWaits => false;

  @override
  bool get lostAccess => false;

  @override
  String? get failure => null;
}

const _nothingFound = SearchRanges<skir.DataValue>(
  size: 100,
  gapId: "reported.gap",
  idOf: canonicalAuthoredValue,
);

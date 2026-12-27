import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// The values of one type that the Realm's game servers report, such as every
/// world. The rows are the values themselves, since no resource is behind them.
abstract interface class PortableReportedRows
    implements PortableFoundRows<skir.DataValue> {
  /// Finds the values that match [text]; an empty text finds all of them.
  void search(String text);

  /// What the servers say about [value], as it was last read; null when no row
  /// of the current search has it.
  skir.ReportedRow? rowOf(skir.DataValue value);

  /// Why values can be absent from the result; null when none can.
  String? get guidance;

  /// Asks the Realm once more what the servers say about [value] now. Null when
  /// it can no longer be found. Fails when the Realm cannot tell.
  Future<skir.ReportedRow?> confirm(skir.DataValue value);
}

/// A host whose search inputs can choose from what the game servers report.
abstract interface class PortableReportedRowsHost {
  /// Opens the values of [type]. Null when no Realm can be asked. The caller
  /// disposes them.
  PortableReportedRows? openReportedRows(skir.TypeDefinitionId type);
}

extension ReportedOnServers on skir.ReportedRow {
  /// What the servers say about this value, one entry for those that say the
  /// same. Empty when every server is online and says the same good thing with
  /// nothing to add, so there is nothing to tell.
  List<ReportedStatement> get statements {
    final groups = <(skir.ServerFact, String?), List<skir.ReportedOnServer>>{};
    for (final server in servers) {
      (groups[(server.answer.says, server.detail)] ??= []).add(server);
    }
    final versions = groups.keys
        .where((group) => group.$1 is skir.ServerFact_factsWrapper)
        .length;
    final agreed = groups.length == 1 && servers.every((it) => it.connected);
    return [
      for (final MapEntry(key: (says, detail), value: servers)
          in groups.entries)
        if (_said(says, detail, differs: versions > 1) case final said?)
          ReportedStatement(
            servers: agreed ? null : servers.map(_nameOf).join(", "),
            says: said,
          )
        else if (!agreed)
          ReportedStatement(
            servers: servers.map(_nameOf).join(", "),
            says: "has it",
          ),
    ];
  }
}

/// That [servers], or every server when it is null, say [says] about a value.
@immutable
final class ReportedStatement {
  const ReportedStatement({required this.servers, required this.says});

  final String? servers;
  final String says;

  @override
  bool operator ==(Object other) =>
      other is ReportedStatement &&
      other.servers == servers &&
      other.says == says;

  @override
  int get hashCode => Object.hash(servers, says);

  @override
  String toString() => switch (servers) {
    final servers? => "$servers: $says",
    null => says,
  };
}

/// What to tell of one answer; null when the server has the value and nothing
/// sets it apart.
String? _said(skir.ServerFact says, String? detail, {required bool differs}) {
  if (says == skir.ServerFact.missing) return "does not have it";
  if (says == skir.ServerFact.unreported) return "no report yet";
  if (says == skir.ServerFact.unreportedOffline) return "never reported";
  if (says == skir.ServerFact.cannotTell) return "cannot tell";
  if (says is! skir.ServerFact_factsWrapper) return "cannot be read";
  return detail ?? (differs ? "has its own version of it" : null);
}

String _nameOf(skir.ReportedOnServer server) =>
    server.connected ? server.answer.name : "${server.answer.name} (offline)";

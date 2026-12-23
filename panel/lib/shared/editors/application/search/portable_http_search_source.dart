part of "portable_search_compiler.dart";

final class _PortableHttpSearchSource extends _PortableRemoteSearchSource {
  _PortableHttpSearchSource({
    required this.provider,
    required super.evaluation,
    required super.providerPath,
  }) : super(selectorDefinitions: provider.selectors);

  final skir.HttpJsonSearchProvider provider;

  @override
  void start(_PortableSearchRequest request) => unawaited(_load(request));

  Future<void> _load(_PortableSearchRequest request) async {
    final context = request.context;
    try {
      final uriText = _text(
        evaluation.evaluate(
          provider.uri,
          query: context,
          selectors: selectorDefinitions,
        ),
      );
      if (uriText == null) {
        throw const FormatException("Search URI must evaluate to text");
      }
      final original = Uri.parse(uriText);
      if (original.scheme != "https" || original.host.isEmpty) {
        throw const FormatException("Search URI must use HTTPS");
      }
      final parameters = Map<String, String>.of(original.queryParameters);
      for (final parameter in provider.parameters) {
        final value = evaluation.evaluate(
          parameter.value,
          query: context,
          selectors: selectorDefinitions,
        );
        if (value is! PortableExpressionAvailable) {
          throw FormatException(
            "Search parameter ${parameter.name} is unavailable",
          );
        }
        final text = _dataText(value.value) ?? "";
        if (!parameter.omitIfEmpty || text.isNotEmpty) {
          parameters[parameter.name] = text;
        }
      }
      final uri = parameters.isEmpty
          ? original
          : original.replace(queryParameters: parameters);
      final response = await _fetch(uri, request);
      if (response == null) return;
      final responseUri = response.request?.url ?? uri;
      if (responseUri.scheme != "https") {
        throw const FormatException("Search redirects must remain on HTTPS");
      }
      final status = response.statusCode;
      if (status < 200 || status >= 300) {
        final message = "Search request returned status $status";
        if (status case 401 || 403) return loseAccess(request, message);
        throw FormatException(message);
      }
      final document = jsonDecode(utf8.decode(response.bodyBytes));
      final catalog = evaluation.environment.catalog;
      final extraBindings =
          <skir.ExpressionBindingId, PortableExpressionBinding>{};
      for (final context in provider.contextBindings) {
        final values = JsonPath(context.path).readValues(document).toList();
        final expected = evaluation.environment.declaredType(
          context.binding.type,
        );
        if (expected == null) {
          throw FormatException(
            "Search context ${context.binding.id.value} has an incomplete type",
          );
        }
        extraBindings[context.binding.id] = PortableExpressionBinding(
          schema: CompletePortablePresentationBinding(expected),
          value: decodePortableJson(
            values.length == 1 ? values.single : values,
            expected,
            catalog,
            r"$",
          ),
        );
      }
      final expected = catalog.concreteType(provider.resultType);
      if (expected == null) {
        throw const FormatException("Search result type is incomplete");
      }
      final values = <skir.DataValue>[];
      final guidance = <SearchGuidance>[];
      for (final (index, source) in JsonPath(
        provider.resultPath,
      ).readValues(document).indexed) {
        try {
          values.add(
            decodePortableJson(
              source,
              expected,
              catalog,
              r"$.results"
              "[$index]",
            ),
          );
        } on FormatException catch (error) {
          guidance.add(
            SearchGuidance(
              id: "$providerPath.invalid.$index",
              title: error.message,
            ),
          );
        }
      }
      finish(
        request,
        SearchSourceSnapshot.ready(
          nodes: _mapHttpValues(values, context, extraBindings),
          guidance: guidance,
        ),
      );
    } on TimeoutException {
      finish(request, _searchError(providerPath, "Search request timed out"));
    } on FormatException catch (error) {
      finish(request, _searchError(providerPath, error.message));
    } on Object catch (error) {
      finish(
        request,
        _searchError(providerPath, "Search provider failed: $error"),
      );
    }
  }

  /// The complete answer from [uri], or null once [request] retired. Retiring
  /// aborts the transfer, also when it timed out.
  Future<Response?> _fetch(Uri uri, _PortableSearchRequest request) =>
      Future.any<Response?>([
        _send(uri, abortTrigger: request.retired),
        // A client may ignore the abort, so this does not wait for it.
        request.retired.then((_) => null),
      ]).timeout(
        Duration(milliseconds: provider.timeoutMilliseconds.clamp(1, 60000)),
      );

  Future<Response> _send(Uri uri, {required Future<void> abortTrigger}) async =>
      Response.fromStream(
        await evaluation.environment.http.send(
          AbortableRequest("GET", uri, abortTrigger: abortTrigger)
            ..headers["Accept"] = "application/json",
        ),
      );

  List<SearchNode> _mapHttpValues(
    Iterable<skir.DataValue> values,
    SearchQueryContext query,
    Map<skir.ExpressionBindingId, PortableExpressionBinding> extraBindings,
  ) {
    return mapValues(
      values,
      provider.key,
      provider.result,
      query,
      within: extraBindings.isEmpty
          ? null
          : _PortableSearchEvaluation(
              environment: evaluation.environment.withBindings(extraBindings),
              queryBinding: evaluation.queryBinding,
            ),
    );
  }
}

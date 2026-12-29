part of "services.dart";

// Shared portable layout vocabulary for service and topology inspectors.
// These helpers assemble nodes and expressions; their supplied bindings keep
// observation and edit ownership in the surrounding presentation host.

skir.PresentationNode _inspectorNode(
  String id,
  skir.PresentationElement element, {
  skir.PresentationHeader? header,
}) => skir.PresentationNode(
  nodeId: id,
  properties: skir.PresentationProperties.defaultInstance,
  element: element,
  header: header,
);

skir.PresentationHeader _inspectorSectionHeader(
  String title, {
  bool? expanded,
  skir.PresentationInsets? padding,
}) => skir.PresentationHeader(
  binding: null,
  title: skir.PresentationHeaderTitle.wrapText(_portableLiteral(title)),
  description: null,
  initiallyExpanded: expanded,
  items: const [],
  headerPadding: padding ?? skir.PresentationInsets.wrapAll(0),
  contentPadding: skir.PresentationInsets.createOnly(
    top: 4,
    left: 0,
    right: 0,
    bottom: 0,
  ),
);

/// Tells below the heading what the selected thing is.
skir.PresentationNode _inspectorExplanation(String id, ServiceKind kind) =>
    _inspectorPadding(
      "$id.explanation",
      _inspectorNode(
        "$id.explanation.text",
        skir.PresentationElement.wrapText(
          _inspectorTextContent(
            _portableLiteral(kind.explanation),
            color: _inspectorSecondary,
            fontSize: 12,
            paragraph: skir.TextParagraph(
              maxLines: null,
              overflow: skir.PresentationTextOverflow.clip,
              softWrap: true,
              selectable: false,
              tone: skir.PresentationTextTone.primary,
            ),
          ),
        ),
      ),
      top: 0,
      sides: 0,
    );

/// The secondary text color of whichever theme shows the inspector.
final _inspectorSecondary = skir.PresentationColor.createBrightness(
  light: _inspectorColor(
    buildTypewriterColors(Brightness.light).contentSecondary,
  ),
  dark: _inspectorColor(
    buildTypewriterColors(Brightness.dark).contentSecondary,
  ),
);

skir.PresentationNode _inspectorSection(
  String id,
  String title,
  List<skir.PresentationNode> children,
) => _inspectorNode(
  id,
  skir.PresentationElement.createSection(
    child: _inspectorPadding(
      "$id.padding",
      _portableColumn("$id.content", children, spacing: 12),
      top: 4,
    ),
    border: null,
  ),
  header: _inspectorSectionHeader(
    title,
    expanded: true,
    padding: skir.PresentationInsets.createSymmetric(
      horizontal: 12,
      vertical: 10,
    ),
  ),
);

skir.PresentationNode _inspectorPadding(
  String id,
  skir.PresentationNode child, {
  double top = 12,
  double sides = 12,
}) => _inspectorNode(
  id,
  skir.PresentationElement.createPadding(
    child: child,
    top: top,
    start: sides,
    end: sides,
    bottom: 12,
  ),
);

skir.PresentationNode _inspectorCard(
  String id,
  String label,
  Color color,
  List<skir.PresentationNode> children,
) => _inspectorNode(
  id,
  skir.PresentationElement.createContainer(
    shape: skir.PresentationContainerShape.rounded,
    foregroundColor: null,
    transition: null,
    shadows: const [],
    backgroundColor: _inspectorColor(color.withAlpha(24)),
    radius: skir.PresentationRadius.medium,
    border: null,
    child: _inspectorPadding(
      "$id.padding",
      _portableColumn("$id.content", [
        _inspectorNode(
          "$id.label",
          skir.PresentationElement.wrapText(
            _inspectorTextContent(
              _portableLiteral(label),
              color: _inspectorColor(color),
              fontSize: 12,
              fontWeight: 600,
              letterSpacing: 0.6,
            ),
          ),
        ),
        ...children,
      ], spacing: 10),
    ),
  ),
);

skir.PresentationNode _inspectorGrid(
  String id,
  List<skir.PresentationNode> children,
) => _inspectorNode(
  id,
  skir.PresentationElement.wrapChildren(
    skir.ChildrenElement.createGrid(
      children: children,
      layout: skir.GridChildrenLayout(
        columns: 2,
        horizontalSpacing: 12,
        verticalSpacing: 12,
      ),
    ),
  ),
);

skir.PresentationNode _inspectorFact(
  String id,
  String label,
  skir.PresentationElement content,
) => _inspectorNode(id, content, header: _inspectorSectionHeader(label));

skir.TextContent _inspectorTextContent(
  skir.ExpressionNode value, {
  skir.PresentationColor? color,
  double? fontSize,
  double? fontWeight,
  double? letterSpacing,
  skir.TextParagraph? paragraph,
}) => skir.TextContent(
  value: value,
  color: color,
  sizing: fontSize == null
      ? null
      : skir.TextSizing.wrapExact(_inspectorNumber(fontSize)!),
  fontWeight: _inspectorNumber(fontWeight),
  letterSpacing: _inspectorNumber(letterSpacing),
  fontItalic: null,
  fontOpticalSize: null,
  fontSlant: null,
  fontWidth: null,
  textAlignment: null,
  lineHeight: null,
  decoration: null,
  semanticLabel: null,
  paragraph: paragraph ?? skir.TextParagraph.defaultInstance,
);

skir.ExpressionNode? _inspectorNumber(double? value) => value == null
    ? null
    : skir.ExpressionNode.wrapLiteral(skir.DataValue.wrapFloat(value));
skir.PresentationColor _inspectorColor(Color color) =>
    skir.PresentationColor.wrapValue(
      skir.ExpressionNode.wrapLiteral(
        skir.DataValue.wrapInteger(color.toARGB32().toString()),
      ),
    );

/// The danger text color of whichever theme shows the inspector.
final _inspectorDanger = skir.PresentationColor.createBrightness(
  light: _inspectorColor(buildTypewriterColors(Brightness.light).contentDanger),
  dark: _inspectorColor(buildTypewriterColors(Brightness.dark).contentDanger),
);

skir.PresentationNode _inspectorConnectionStatus(
  String id,
  skir.ExpressionBindingId binding,
) => _inspectorNode(
  id,
  skir.PresentationElement.createStatus(
    value: _portableRead(binding),
    cases: [
      _inspectorStatusCase("Connected", "Connected", skir.StatusTone.online),
      _inspectorStatusCase("Offline", "Offline", skir.StatusTone.offline),
    ],
    fallback: skir.StatusAppearance(
      tone: skir.StatusTone.unknownStatus,
      label: null,
      options: null,
    ),
  ),
);

skir.StatusCase _inspectorStatusCase(
  String value,
  String label,
  skir.StatusTone tone,
) => skir.StatusCase(
  match: skir.DataValue.wrapStringValue(value),
  appearance: skir.StatusAppearance(
    tone: tone,
    label: _portableLiteral(label),
    options: null,
  ),
);

skir.PresentationNode _inspectorRuntimeStatus(
  String id,
  skir.ExpressionBindingId binding,
) => _inspectorNode(
  id,
  skir.PresentationElement.createStatus(
    value: _portableRead(binding),
    cases: [
      for (final status in ChildRuntimeStatusKey.all)
        _inspectorStatusCase(
          status.key,
          childRuntimeStatusLabel(status),
          switch (status) {
            skir.ChildRuntimeStatus.active => skir.StatusTone.active,
            skir.ChildRuntimeStatus.staging => skir.StatusTone.inProgress,
            skir.ChildRuntimeStatus.quiescing => skir.StatusTone.paused,
            skir.ChildRuntimeStatus.drifted ||
            skir.ChildRuntimeStatus.rolledBack => skir.StatusTone.warning,
            skir.ChildRuntimeStatus.failed => skir.StatusTone.danger,
            skir.ChildRuntimeStatus.absent => skir.StatusTone.inactive,
            skir.ChildRuntimeStatus_unknown() => skir.StatusTone.unknownStatus,
          },
        ),
    ],
    fallback: skir.StatusAppearance(
      tone: skir.StatusTone.unknownStatus,
      label: null,
      options: null,
    ),
  ),
);

skir.PresentationNode _inspectorHostStatus(
  String id,
  skir.ExpressionBindingId binding,
) => _inspectorNode(
  id,
  skir.PresentationElement.createStatus(
    value: _portableRead(binding),
    cases: [
      for (final status in HostRuntimeStatusKey.all)
        _inspectorStatusCase(
          status.key,
          hostRuntimeStatusLabel(status),
          switch (status) {
            skir.HostRuntimeStatus.active => skir.StatusTone.active,
            skir.HostRuntimeStatus.reconciling => skir.StatusTone.inProgress,
            skir.HostRuntimeStatus.drifted => skir.StatusTone.warning,
            skir.HostRuntimeStatus.failed => skir.StatusTone.danger,
            skir.HostRuntimeStatus.offline => skir.StatusTone.offline,
            skir.HostRuntimeStatus_unknown() => skir.StatusTone.unknownStatus,
          },
        ),
    ],
    fallback: skir.StatusAppearance(
      tone: skir.StatusTone.unknownStatus,
      label: null,
      options: null,
    ),
  ),
);

skir.PresentationElement _inspectorRelativeTime(
  skir.ExpressionBindingId binding,
) => skir.PresentationElement.createConditional(
  condition: portableCall("value.is_null", [_portableRead(binding)]),
  whenTrue: _portableText("${binding.value}.never", _portableLiteral("Never")),
  whenFalse: _inspectorNode(
    "${binding.value}.relative",
    skir.PresentationElement.createRelativeTime(
      value: _portableRead(binding),
      style: skir.RelativeTimeStyle.natural,
      timeZone: skir.DateTimeZone.local,
      options: null,
    ),
  ),
);

skir.PresentationElement _inspectorDateTime(skir.ExpressionBindingId binding) =>
    skir.PresentationElement.createDateTime(
      value: _portableRead(binding),
      format: _portableLiteral("yyyy/MM/dd HH:mm:ss"),
      timeZone: skir.DateTimeZone.local,
      options: null,
    );

skir.PresentationNode _inspectorMessage(
  String id,
  skir.ExpressionBindingId binding,
) => _inspectorNode(
  "$id.visible",
  skir.PresentationElement.createConditional(
    condition: portableCall("boolean.not", [
      portableCall("value.equals", [
        _portableRead(binding),
        _portableLiteral("None"),
      ]),
    ]),
    whenTrue: _inspectorFact(
      id,
      "Message",
      skir.PresentationElement.wrapText(
        _inspectorTextContent(_portableRead(binding), color: _inspectorDanger),
      ),
    ),
    whenFalse: null,
  ),
);

skir.PresentationNode _inspectorWorkload(
  String id,
  String title,
  String label,
  Color color,
  skir.ExpressionBindingId binding,
  List<skir.PresentationNode> fields,
) => _inspectorCard(id, title, color, [
  _inspectorNode(
    "$id.mode",
    skir.PresentationElement.createConditional(
      condition: _portableRead(binding),
      whenTrue: _portableColumn("$id.fields", fields, spacing: 12),
      whenFalse: _portableColumn("$id.disabled", const []),
    ),
    header: skir.PresentationHeader(
      binding: _portableReference(binding),
      title: skir.PresentationHeaderTitle.wrapText(_portableLiteral(label)),
      description: null,
      initiallyExpanded: null,
      items: [
        skir.HeaderItem.createBooleanToggle(
          itemId: skir.HeaderItemId(
            namespace: "serviceHost",
            name: "$id.enabled",
          ),
          label: _portableLiteral(label),
          checked: _portableRead(binding),
          action: skir.EditorAction.wrapLocal(
            skir.LocalEditorAction.createSetValue(
              target: _portableReference(binding),
              value: portableCall("boolean.not", [_portableRead(binding)]),
            ),
          ),
          tooltip: _portableLiteral(label),
          priority: null,
          visibleIf: null,
          enabledIf: null,
          confirmation: null,
          placement: skir.HeaderActionPlacement.beforeTitle,
        ),
      ],
      headerPadding: skir.PresentationInsets.wrapAll(0),
      contentPadding: skir.PresentationInsets.createOnly(
        top: 8,
        left: 0,
        right: 0,
        bottom: 0,
      ),
    ),
  ),
]);

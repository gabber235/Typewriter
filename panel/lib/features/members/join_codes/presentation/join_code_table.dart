import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// Desktop table presentation of active invitation codes.
///
/// Rows expose pointer and keyboard operations through
/// [JoinCodeTableRowShortcuts]. This widget owns focus and selection visuals,
/// while the route owns selection and providers supply observed data. Row
/// controls submit prepared repository commands through shared local work.
class JoinCodesTable extends HookConsumerWidget {
  const JoinCodesTable({
    required this.codes,
    required this.selectedCodes,
    required this.onRevokeSelection,
    super.key,
  });

  final List<skir.JoinCode> codes;
  final ValueNotifier<Set<skir.RecordId>> selectedCodes;
  final VoidCallback onRevokeSelection;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final focusedCodeId = useState<skir.RecordId?>(null);
    final revoking = useButtonControllers();
    final animated = useAnimatedTable(
      items: codes,
      identity: (code) => code.code,
      removedItemBuilder: (context, code, animation) => _buildCodeRow(
        context,
        ref,
        code,
        selectedCodes.value.contains(code.code),
        focusedCodeId,
        revoking(code.code),
        theme,
      ),
    );

    final allSelected =
        codes.isNotEmpty && selectedCodes.value.length == codes.length;
    final someSelected =
        selectedCodes.value.isNotEmpty &&
        selectedCodes.value.length < codes.length;

    return SliverFillRemaining(
      hasScrollBody: false,
      child: AnimatedTable(
        key: animated.key,
        initialItemCount: animated.items.length,
        columnWidths: const {
          0: FixedColumnWidth(48),
          1: FlexColumnWidth(2),
          2: IntrinsicColumnWidth(),
          3: IntrinsicColumnWidth(),
          4: FixedColumnWidth(80),
        },
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        headerRows: [
          TableRow(
            decoration: BoxDecoration(color: Surface.colorOf(context)),
            children: [
              TableCell(
                verticalAlignment: TableCellVerticalAlignment.middle,
                child: StaggerEntrance(
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: context.spacing.space2,
                      vertical: context.spacing.space3,
                    ),
                    child: Checkbox(
                      value: allSelected,
                      mixed: someSelected && !allSelected,
                      semanticLabel: "Select all",
                      onChanged: (value) {
                        if (allSelected || someSelected) {
                          selectedCodes.value = {};
                        } else {
                          selectedCodes.value = codes
                              .map((code) => code.code)
                              .toSet();
                        }
                      },
                    ),
                  ),
                ),
              ),
              _headerCell(context, theme, "Join Code"),
              _headerCell(context, theme, "Type"),
              _headerCell(context, theme, "Expires"),
              const TableCell(child: SizedBox.shrink()),
            ],
          ),
        ],
        emptyBuilder: (context) => const StandIn(
          title: "No active join codes",
          text: "Generate one above and share it with whoever should join.",
          behind: ShimmerRows(row: joinCodeShimmer),
        ),
        transitionBuilder: (context, animation, child) =>
            ElasticTransition(animation: animation, child: child),
        tableBuilder: (context, table) => Surface(
          color: Surface.colorOf(context),
          child: Container(
            decoration: BoxDecoration(
              color: Colors.transparent,
              borderRadius: context.shapes.mediumBorderRadius,
            ),
            clipBehavior: Clip.antiAlias,
            child: table,
          ),
        ),
        rowBuilder: (context, index, animation) {
          final code = animated.items[index];
          return _buildCodeRow(
            context,
            ref,
            code,
            selectedCodes.value.contains(code.code),
            focusedCodeId,
            revoking(code.code),
            theme,
          );
        },
      ),
    );
  }

  TableCell _headerCell(BuildContext context, ThemeData theme, String label) {
    return TableCell(
      child: StaggerEntrance(
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: context.spacing.space2,
            vertical: context.spacing.space3,
          ),
          child: Text(
            label,
            style: theme.textTheme.labelMedium!.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }

  TableRow _buildCodeRow(
    BuildContext context,
    WidgetRef ref,
    skir.JoinCode code,
    bool isSelected,
    ValueNotifier<skir.RecordId?> focusedCodeId,
    ButtonController revoking,
    ThemeData theme,
  ) {
    final isFocused = focusedCodeId.value == code.code;
    final fullUrl = joinCodeUrl(code.code);

    final copyButton = GlobalObjectKey("copy $fullUrl");
    void copy() =>
        _copyToClipboard(copyButton.currentContext ?? context, fullUrl);

    void toggleSelection() {
      if (isSelected) {
        selectedCodes.value = selectedCodes.value
            .where((selected) => selected != code.code)
            .toSet();
        return;
      }
      selectedCodes.value = {...selectedCodes.value, code.code};
    }

    void updateFocus(bool focused) {
      if (focused) {
        focusedCodeId.value = code.code;
      } else if (focusedCodeId.value == code.code) {
        focusedCodeId.value = null;
      }
    }

    Widget withShortcuts(Widget child) => JoinCodeTableRowShortcuts(
      onToggleSelection: toggleSelection,
      onSelectAll: () => selectedCodes.value = codes.map((c) => c.code).toSet(),
      onClearSelection: () => selectedCodes.value = {},
      onCopy: copy,
      isSelected: isSelected,
      hasSelection: selectedCodes.value.isNotEmpty,
      onRevoke: revoking.press,
      onRevokeSelection: onRevokeSelection,
      onFocusChange: updateFocus,
      child: child,
    );

    return TableRow(
      key: ValueKey(code.code),
      decoration: selectableRowDecoration(
        context,
        selected: isSelected,
        focused: isFocused,
      ),
      children: [
        TableCell(
          verticalAlignment: TableCellVerticalAlignment.middle,
          child: StaggerEntrance(
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: context.spacing.space2,
                vertical: context.spacing.space3,
              ),
              child: withShortcuts(
                Checkbox(
                  value: isSelected,
                  onChanged: (_) => toggleSelection(),
                ),
              ),
            ),
          ),
        ),
        TableCell(
          child: StaggerEntrance(
            child: withShortcuts(
              Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: context.spacing.space2,
                  vertical: context.spacing.space3,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: HiddenText(
                          code.code.id,
                          what: "join code",
                          prefix: joinCodeUrlPrefix,
                          style: theme.textTheme.bodyMedium!.technical.copyWith(
                            fontSize: 13,
                            color: theme.colorScheme.onSurface,
                          ),
                        ),
                      ),
                    ),
                    SizedBox(width: context.spacing.space2),
                    Button.icon(
                      key: copyButton,
                      label: "Copy Join Code",
                      command: ItemCommands.copy,
                      icon: const Icon(Icons.copy),
                      size: ButtonSize.small,
                      onPressed: copy,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        TableCell(
          child: StaggerEntrance(
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: context.spacing.space2,
                vertical: context.spacing.space3,
              ),
              child: JoinCodeTypeBadges(code: code),
            ),
          ),
        ),
        TableCell(
          child: StaggerEntrance(
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: context.spacing.space2,
                vertical: context.spacing.space3,
              ),
              child: CountdownBadge(
                start: code.createdAt,
                end: code.expiresAt,
                onExpired: () {
                  selectedCodes.value = selectedCodes.value
                      .where((selected) => selected != code.code)
                      .toSet();
                },
              ),
            ),
          ),
        ),
        TableCell(
          child: StaggerEntrance(
            child: withShortcuts(
              JoinCodeRowActions(code: code, revoking: revoking),
            ),
          ),
        ),
      ],
    );
  }

  void _copyToClipboard(BuildContext context, String text) {
    Clipboard.setData(ClipboardData(text: text));
    Notices.of(context).done("Join code copied");
  }
}

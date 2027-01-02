// The bare field everything else in the panel is kept from, to draw our own.
import "package:material_ui/material_ui.dart" show TextField;
import "package:typewriter_panel/typewriter_panel.dart";

/// How the list below a dropdown differs from every other list.
@immutable
final class DropdownListLook {
  const DropdownListLook({
    this.color,
    this.shape,
    this.padding,
    this.width,
    this.height,
  });

  final Color? color;
  final OutlinedBorder? shape;
  final EdgeInsetsGeometry? padding;
  final double? width;
  final double? height;
}

/// Picks one of many choices from a list that opens below it.
///
/// It looks like a field, because it holds a value like one. The keyboard only
/// stands on it. Enter, Space or a click opens the list, choosing or Escape
/// brings the keyboard back, and the key for the next control goes straight on.
class Dropdown<T extends Object> extends StatelessWidget {
  const Dropdown({
    required this.choices,
    required this.selected,
    required this.onSelected,
    this.enabled = true,
    this.defaultValue,
    this.initialization = SelectionInitializationPolicy.automatic,
    this.semanticLabel,
    this.semanticHint,
    this.look = const FieldLook(),
    this.list = const DropdownListLook(),
    this.searchable,
    this.onTyped,
    this.focusNode,
    this.controller,
    this.statesController,
    super.key,
  });

  final List<Choice<T>> choices;
  final T? selected;
  final ValueChanged<T>? onSelected;
  final bool enabled;
  final T? defaultValue;
  final SelectionInitializationPolicy initialization;

  /// What the choice is about, for a screen reader.
  final String? semanticLabel;
  final String? semanticHint;
  final FieldLook look;
  final DropdownListLook list;

  /// Whether the list has a search. A long list has one by itself.
  final bool? searchable;

  /// Allows a value that is not in the list and receives what was typed.
  final ValueChanged<String>? onTyped;
  final FocusNode? focusNode;

  /// Opens and closes the list from elsewhere.
  final AnchoredPopupController? controller;
  final WidgetStatesController? statesController;

  @override
  Widget build(BuildContext context) {
    final current = choices
        .where((choice) => choice.value == selected)
        .firstOrNull;
    return SelectionInitialization<T>(
      selected: selected,
      defaultValue: defaultValue,
      choices: [
        for (final choice in choices)
          if (choice.enabled) choice.value,
      ],
      enabled: enabled,
      policy: initialization,
      onSelected: onSelected == null
          ? null
          : (value) {
              if (value != null) onSelected!(value);
            },
      child: _DropdownField(
        enabled: enabled && onSelected != null,
        semanticLabel: semanticLabel,
        semanticHint: semanticHint,
        semanticValue: current?.label,
        look: look.copyWith(leading: look.leading ?? current?.mark),
        list: list,
        focusNode: focusNode,
        controller: controller,
        statesController: statesController,
        count: choices.length,
        searchable: searchable ?? (onTyped != null ? true : null),
        searchHint: current?.label ?? look.hint,
        menu: (search, {required width, required close, required leave}) =>
            ChoiceMenu(
              width: width,
              search: search,
              searchable: searchable,
              onLeave: leave,
              typedLabel: onTyped == null ? null : (typed) => "Use “$typed”",
              onTyped: onTyped == null
                  ? null
                  : (typed) {
                      close();
                      onTyped!(typed);
                    },
              sections: [
                ChoiceMenuSection(
                  entries: [
                    for (final choice in choices)
                      ChoiceMenuEntry(
                        label: choice.label,
                        icon: choice.mark,
                        color: choice.color,
                        detail: choice.detail,
                        content: choice.content,
                        enabled: choice.enabled,
                        note: choice.note,
                        checked: choice.value == selected,
                        onSelected: () {
                          close();
                          onSelected?.call(choice.value);
                        },
                      ),
                  ],
                ),
              ],
            ),
        face: (input) =>
            input ??
            DefaultTextStyle.merge(
              textAlign: look.shape.align,
              // Enlarged, it takes the lines it needs instead of being cut.
              maxLines: hasEnlargedText(context) ? null : 1,
              overflow: hasEnlargedText(context) ? null : TextOverflow.ellipsis,
              style: current == null
                  ? Theme.of(context).textTheme.bodyMedium!
                        .copyWith(color: context.colors.contentSecondary)
                        .merge(look.shape.hint)
                  : Theme.of(context).textTheme.bodyMedium!
                        .merge(look.shape.text),
              child: SizedBox(
                width: double.infinity,
                child:
                    current?.content ??
                    Text(current?.label ?? look.hint ?? "Choose one"),
              ),
            ),
      ),
    );
  }
}

typedef _DropdownMenuBuilder = Widget Function(
  ChoiceSearch? search, {
  required double width,
  required VoidCallback close,
  required void Function({required bool forward}) leave,
});

/// The field of a [Dropdown], and the list that hangs below it.
///
/// Opening it turns the field itself into the search, so a person types right
/// where they are and the list only shows what is left.
class _DropdownField extends HookWidget {
  const _DropdownField({
    required this.enabled,
    required this.look,
    required this.list,
    required this.menu,
    required this.face,
    required this.count,
    this.searchable,
    this.searchHint,
    this.semanticLabel,
    this.semanticHint,
    this.semanticValue,
    this.focusNode,
    this.controller,
    this.statesController,
  });

  final bool enabled;
  final FieldLook look;
  final DropdownListLook list;
  final _DropdownMenuBuilder menu;

  /// Shows what is chosen. While the list is open it gets the search to put in
  /// its place, or null when there is none.
  final Widget Function(Widget? input) face;

  /// How many choices there are.
  final int count;
  final bool? searchable;
  final String? searchHint;

  final String? semanticLabel;
  final String? semanticHint;
  final String? semanticValue;
  final FocusNode? focusNode;
  final AnchoredPopupController? controller;
  final WidgetStatesController? statesController;

  @override
  Widget build(BuildContext context) {
    final ownNode = useFocusNode(debugLabel: "Dropdown");
    final node = focusNode ?? ownNode;
    final ownController = useMemoized(AnchoredPopupController.new);
    useEffect(() => ownController.dispose, [ownController]);
    final popup = controller ?? ownController;
    useListenable(popup);
    final open = popup.presentation == PopupPresentation.focused;
    final typing = useFocusNode(debugLabel: "Dropdown search");
    final search = useMemoized(ChoiceSearch.new);
    useEffect(() => search.dispose, [search]);
    // A short list on a touch screen is picked faster than its keyboard opens.
    final writes = searchable ?? (!usesTouch || count > ChoiceMenu.glance);
    search.writes = writes;
    final focused = useState(false);
    final still = MediaQuery.disableAnimationsOf(context);
    final field = useMemoized(GlobalKey.new);
    // The list is as wide as the field, which has no size while it builds.
    final fieldWidth = useRef(0.0);
    useEffect(() {
      void changed() {
        fieldWidth.value = field.currentContext?.size?.width ?? 0;
        // The search disappears with the list, so the field takes over.
        if (popup.presentation == PopupPresentation.closed && typing.hasFocus) {
          node.requestFocus();
        }
      }

      popup.addListener(changed);
      return () => popup.removeListener(changed);
    }, [popup, node, typing]);
    useEffect(() {
      if (!open) return null;
      search.query.clear();
      final keyboard = writes ? typing : node;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) keyboard.requestFocus();
      });
      // The list has no use without its field. A window that loses the
      // keyboard keeps it open, because there the focus rests on a scope.
      void moved() {
        final now = FocusManager.instance.primaryFocus;
        if (now == null || now is FocusScopeNode) return;
        if (now != typing && now != node) popup.close();
      }

      FocusManager.instance.addListener(moved);
      return () => FocusManager.instance.removeListener(moved);
    }, [open, writes, node]);
    useEffect(() {
      statesController
        ?..update(WidgetState.focused, focused.value || open)
        ..update(WidgetState.disabled, !enabled)
        ..update(WidgetState.error, look.error != null);
      return null;
    }, [statesController, focused.value, open, enabled, look.error]);
    useEffect(() {
      if (enabled || !open) return null;
      WidgetsBinding.instance.addPostFrameCallback((_) => popup.close());
      return null;
    }, [enabled]);

    /// Whether [event] is a key that erases, with nothing left to erase. It
    /// must not go on to whatever the page removes with the same key.
    bool erasesNothing(KeyEvent event) =>
        writes &&
        event is! KeyUpEvent &&
        search.query.text.isEmpty &&
        FieldCommands.eraseBefore.read(event) != null;

    void close() => popup.close();
    void leave({required bool forward}) {
      popup.close();
      node.requestFocus();
      WidgetsBinding.instance
        ..addPostFrameCallback((_) {
          if (!context.mounted) return;
          Actions.invoke(
            context,
            forward ? const NextFocusIntent() : const PreviousFocusIntent(),
          );
        })
        ..ensureVisualUpdate();
    }

    Widget buildMenu(double width) {
      final body = menu(search, width: width, close: close, leave: leave);
      return TapRegion(
        groupId: popup,
        // A click in the list leaves the cursor in the search.
        child: TextFieldTapRegion(
          child: list.padding == null
              ? body
              : Padding(padding: list.padding!, child: body),
        ),
      );
    }

    void show(VoidCallback showPopup) {
      if (!enabled) return;
      node.requestFocus();
      if (!context.isMobile) return showPopup();
      unawaited(
        showPanelSheet<void>(
          context: context,
          builder: (sheet) => menu(
            null,
            width: double.infinity,
            close: Navigator.of(sheet).pop,
            leave: ({required forward}) => Navigator.of(sheet).pop(),
          ),
        ),
      );
    }

    final wrong = look.error != null;
    final colors = context.colors;
    final quiet = open || focused.value
        ? colors.contentPrimary
        : colors.contentSecondary;

    final valueStyle = Theme.of(context).textTheme.bodyMedium!
        .merge(look.shape.text);
    final input = open && writes
        ? TextField(
            controller: search.query,
            focusNode: typing,
            style: valueStyle,
            cursorColor: colors.focusRing,
            decoration: InputDecoration(
              isCollapsed: true,
              contentPadding: EdgeInsets.zero,
              filled: false,
              hintText: searchHint ?? "Search",
              hintStyle: valueStyle.copyWith(
                color: colors.contentSecondary.withValues(alpha: 0.75),
              ),
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
            ),
          )
        : null;

    Widget well(VoidCallback showPopup) => Well(
      open: open,
      enabled: enabled,
      mark: wrong ? colors.danger : null,
      ring: focused.value || open ? colors.focusRing : null,
      fill: look.shape.fill,
      side: look.shape.side,
      borderRadius:
          look.shape.radius ??
          const BorderRadius.all(Radius.circular(Well.radius)),
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minHeight: look.shape.compact ? 28 : controlHeight,
        ),
        child: IconTheme.merge(
          data: IconThemeData(
            size: 18,
            color: wrong ? colors.contentDanger : quiet,
          ),
          child: Row(
            children: [
              if (look.leading case final leading?)
                Padding(
                  padding: const EdgeInsets.only(left: 11),
                  child: leading,
                ),
              Expanded(
                child: Padding(
                  padding:
                      look.shape.padding ??
                      EdgeInsets.only(
                        left: look.leading == null ? 11 : 9,
                        right: 6,
                        top: look.shape.compact
                            ? context.spacing.space1
                            : context.spacing.space2,
                        bottom: look.shape.compact
                            ? context.spacing.space1
                            : context.spacing.space2,
                      ),
                  child: face(input),
                ),
              ),
              ...look.trailing,
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                excludeFromSemantics: true,
                onTap: !enabled
                    ? null
                    : open
                    ? close
                    : () => show(showPopup),
                child: Padding(
                  padding: EdgeInsets.only(right: context.spacing.space2),
                  child: AnimatedRotation(
                    turns: open ? 0.5 : 0,
                    duration: still
                        ? Duration.zero
                        : const Duration(milliseconds: 180),
                    curve: Curves.easeOutBack,
                    child: Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 20,
                      color: quiet,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    return AnchoredPopup(
      controller: popup,
      previews: false,
      takesFocus: false,
      offset: const Offset(0, 6),
      maxWidth: double.infinity,
      maxHeight: list.height ?? 340,
      color: list.color,
      shape: list.shape,
      popupBuilder: (_, _) =>
          buildMenu(list.width ?? max(200, fieldWidth.value)),
      builder: (context, showPopup) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          KeyedSubtree(
            key: field,
            child: TapRegion(
              groupId: popup,
              onTapOutside: open ? (_) => close() : null,
              // Around the keys of the list, which come first.
              child: DefaultTextEditingShortcuts(
                child: Focus(
                  canRequestFocus: false,
                  skipTraversal: true,
                  includeSemantics: false,
                  onKeyEvent: (_, event) {
                    if (!open) return KeyEventResult.ignored;
                    if (NavigationCommands.dismiss.read(event) != null) {
                      if (event is KeyDownEvent) close();
                      return KeyEventResult.handled;
                    }
                    if (erasesNothing(event)) return KeyEventResult.handled;
                    return search.read(event);
                  },
                  child: Semantics(
                    container: true,
                    explicitChildNodes: true,
                    button: true,
                    expanded: open,
                    enabled: enabled,
                    label: semanticLabel,
                    hint: semanticHint,
                    value: semanticValue ?? look.hint,
                    onTap: enabled ? () => show(showPopup) : null,
                    child: FocusableActionDetector(
                      enabled: enabled,
                      focusNode: node,
                      onShowFocusHighlight: (on) => focused.value = on,
                      actions: {
                        ActivateIntent: CallbackAction<ActivateIntent>(
                          onInvoke: (_) {
                            show(showPopup);
                            return null;
                          },
                        ),
                      },
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        excludeFromSemantics: true,
                        onTap: !enabled
                            ? null
                            : !open
                            ? () => show(showPopup)
                            : writes
                            ? typing.requestFocus
                            : close,
                        child: well(showPopup),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          FieldMessage(look: look, enabled: enabled),
        ],
      ),
    );
  }
}

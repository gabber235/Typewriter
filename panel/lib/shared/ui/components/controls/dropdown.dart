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
        face: (input, {aimed}) =>
            input ??
            DefaultTextStyle.merge(
              textAlign: look.shape.align,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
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

/// Picks any number of choices from a list that stays open while a person ticks
/// them.
///
/// What is picked lies in the field as chips that can be taken out right there.
class MultiDropdown<T extends Object> extends StatelessWidget {
  const MultiDropdown({
    required this.choices,
    required this.selected,
    required this.onChanged,
    this.enabled = true,
    this.semanticLabel,
    this.look = const FieldLook(),
    this.searchable,
    this.focusNode,
    this.controller,
    super.key,
  });

  final List<Choice<T>> choices;
  final List<T> selected;

  /// Receives every picked value, in the order of [choices].
  final ValueChanged<List<T>>? onChanged;
  final bool enabled;

  /// What the choices are about, for a screen reader.
  final String? semanticLabel;
  final FieldLook look;

  final bool? searchable;
  final FocusNode? focusNode;
  final AnchoredPopupController? controller;

  void _set(T value, {required bool picked}) => onChanged?.call([
    for (final choice in choices)
      if (choice.value == value ? picked : selected.contains(choice.value))
        choice.value,
  ]);

  @override
  Widget build(BuildContext context) {
    final picked = [
      for (final choice in choices)
        if (selected.contains(choice.value)) choice,
    ];
    final available = enabled && onChanged != null;
    final removable = [
      for (final choice in picked)
        if (choice.enabled) choice,
    ];
    return _DropdownField(
      enabled: available,
      semanticLabel: semanticLabel,
      semanticValue: picked.isEmpty
          ? null
          : picked.map((choice) => choice.label).join(", "),
      look: look,
      list: const DropdownListLook(),
      focusNode: focusNode,
      controller: controller,
      padding: picked.isEmpty
          ? null
          : const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
      count: choices.length,
      searchable: searchable,
      chips: removable.length,
      onTakeOut: (index) => _set(removable[index].value, picked: false),
      menu: (search, {required width, required close, required leave}) =>
          ChoiceMenu(
            width: width,
            search: search,
            several: true,
            searchable: searchable,
            onLeave: leave,
            sections: [
              ChoiceMenuSection(
                entries: [
                  for (final choice in choices)
                    ChoiceMenuEntry(
                      label: choice.label,
                      color: choice.color,
                      // Its color already shows in its name.
                      detail: choice.detail ?? choice.icon,
                      content: choice.content,
                      enabled: choice.enabled,
                      note: choice.note,
                      checked: selected.contains(choice.value),
                      onSelected: () => _set(
                        choice.value,
                        picked: !selected.contains(choice.value),
                      ),
                    ),
                ],
              ),
            ],
          ),
      face: (input, {aimed}) => picked.isEmpty
          ? input ??
                Text(
                  look.hint ?? "Choose any",
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodyMedium!
                      .copyWith(color: context.colors.contentSecondary)
                      .merge(look.shape.hint),
                )
          : Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final choice in picked)
                  PickedChip(
                    key: ValueKey(choice.value),
                    label: choice.label,
                    color: choice.color,
                    aimed: aimed != null && choice == removable[aimed],
                    onRemoved: available && choice.enabled
                        ? () => _set(choice.value, picked: false)
                        : null,
                  ),
                if (input != null)
                  // It grows with what is typed and moves to a new line when
                  // the chips leave too little room.
                  IntrinsicWidth(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minWidth: 48),
                      child: input,
                    ),
                  ),
              ],
            ),
    );
  }
}

/// A picked value that can be taken out again.
class PickedChip extends HookWidget {
  const PickedChip({
    required this.label,
    this.color,
    this.aimed = false,
    this.onRemoved,
    super.key,
  });

  final String label;
  final Color? color;

  /// Whether the keyboard is on it, so that Backspace takes it out.
  final bool aimed;

  /// Takes it out, or null when it has to stay.
  final VoidCallback? onRemoved;

  @override
  Widget build(BuildContext context) {
    final hovered = useState(false);
    final colors = context.colors;
    final fill = Color.alphaBlend(
      (color ?? colors.contentPrimary).withValues(
        alpha: aimed
            ? 0.9
            : color == null
            ? 0.12
            : 0.24,
      ),
      Surface.colorOf(context),
    );
    final ink = (color ?? colors.contentPrimary).readableOn(
      fill,
      contrast: identityTextContrast,
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: fill,
        borderRadius: const BorderRadius.all(Radius.circular(6)),
      ),
      child: SizedBox(
        height: MediaQuery.textScalerOf(context).scale(24),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Padding(
                padding: EdgeInsets.only(
                  left: context.spacing.space2,
                  right: onRemoved == null ? context.spacing.space2 : 2,
                ),
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.chipLabel
                      ?.copyWith(color: ink),
                ),
              ),
            ),
            if (onRemoved case final onRemoved?)
              Semantics(
                button: true,
                label: "Remove $label",
                onTap: onRemoved,
                excludeSemantics: true,
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  onEnter: (_) => hovered.value = true,
                  onExit: (_) => hovered.value = false,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: onRemoved,
                    child: Padding(
                      padding: const EdgeInsets.all(3),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: ink.withValues(
                            alpha: hovered.value ? 0.22 : 0,
                          ),
                          borderRadius: const BorderRadius.all(
                            Radius.circular(5),
                          ),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(2),
                          child: Icon(
                            Icons.close_rounded,
                            size: 14,
                            color: ink,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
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

/// The field both dropdowns share, and the list that hangs below it.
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
    this.chips = 0,
    this.onTakeOut,
    this.semanticLabel,
    this.semanticHint,
    this.semanticValue,
    this.focusNode,
    this.controller,
    this.statesController,
    this.padding,
  });

  final bool enabled;
  final FieldLook look;
  final DropdownListLook list;
  final _DropdownMenuBuilder menu;

  /// Shows what is chosen. While the list is open it gets the search to put in
  /// its place, or null when there is none, and the chip the keyboard is on.
  final Widget Function(Widget? input, {int? aimed}) face;

  /// How many choices there are.
  final int count;
  final bool? searchable;
  final String? searchHint;

  /// How many chosen chips stand before the search and can be taken out.
  final int chips;
  final ValueChanged<int>? onTakeOut;
  final String? semanticLabel;
  final String? semanticHint;
  final String? semanticValue;
  final FocusNode? focusNode;
  final AnchoredPopupController? controller;
  final WidgetStatesController? statesController;
  final EdgeInsetsGeometry? padding;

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
    // The cursor walks on from the start of the text over the chips.
    final aim = useState<int?>(null);
    int? aimedNow() => switch (aim.value) {
      final at? when open && at < chips => at,
      _ => null,
    };
    final aimed = aimedNow();
    final still = MediaQuery.disableAnimationsOf(context);
    final field = useMemoized(GlobalKey.new);
    // The search stands elsewhere once the last chip is gone, and has to keep
    // the keyboard on its way there.
    final searchKey = useMemoized(GlobalKey.new);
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
      aim.value = null;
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

    useEffect(() {
      var text = search.query.text;
      void typed() {
        if (search.query.text != text) aim.value = null;
        text = search.query.text;
      }

      search.query.addListener(typed);
      return () => search.query.removeListener(typed);
    }, [search]);

    /// Walks over the chips with [event]. False when it is not about them.
    bool walk(KeyEvent event) {
      // Keys may come faster than frames.
      final aimed = aimedNow();
      if (!writes || event is KeyUpEvent) return false;
      if (HeldCommands.biggerSteps.isHeld) return false;
      final forward = switch (FieldCommands.walkChoices.read(event)?.argument) {
        TraversalDirection.left => false,
        TraversalDirection.right => true,
        final Object? other => () {
          // On to the list, so the chips let go.
          if (other != null) aim.value = null;
          return null;
        }(),
      };
      if (forward == null) return false;
      if (aimed == null) {
        final cursor = search.query.selection;
        if (forward || chips == 0) return false;
        if (!cursor.isCollapsed || cursor.baseOffset > 0) return false;
        aim.value = chips - 1;
      } else if (forward) {
        aim.value = aimed + 1 < chips ? aimed + 1 : null;
      } else {
        aim.value = max(0, aimed - 1);
      }
      return true;
    }

    /// Takes out a chip with [event]. False when it is not about them.
    ///
    /// Read as a key and not as a text intent, which a browser never sends.
    bool erase(KeyEvent event) {
      final aimed = aimedNow();
      if (!writes || event is KeyUpEvent) return false;
      if (aimed == null && search.query.text.isNotEmpty) return false;
      if (FieldCommands.eraseBefore.read(event) == null) return false;
      // Holding the key that empties the search must not go on to the chips.
      if (chips == 0 || event is KeyRepeatEvent) return true;
      onTakeOut?.call(aimed ?? chips - 1);
      aim.value = aimed == null || chips == 1 ? null : max(0, aimed - 1);
      return true;
    }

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
            key: searchKey,
            controller: search.query,
            focusNode: typing,
            showCursor: aimed == null,
            onTap: () => aim.value = null,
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
                      padding ??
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
                  child: face(input, aimed: aimed),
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
                    if (walk(event) || erase(event)) {
                      return KeyEventResult.handled;
                    }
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

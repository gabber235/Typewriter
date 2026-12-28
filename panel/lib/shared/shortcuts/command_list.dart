import "package:typewriter_panel/typewriter_panel.dart";

/// Every command of the panel, in the order the overview shows them.
///
/// A command that is missing here has no keys. The command list test also
/// fails on commands nobody uses, so remove one here with its last use.
const commandGroups = [
  GeneralCommands.group,
  ItemCommands.group,
  BoardCommands.group,
  NavigationCommands.group,
  SearchCommands.group,
  FieldCommands.group,
  SidePanelCommands.group,
  HeldCommands.group,
];

/// The commands of all [commandGroups].
final allCommands = List<Command>.unmodifiable(
  commandGroups.expand((group) => group.commands),
);

/// Commands that work wherever the user is.
abstract final class GeneralCommands {
  static const search = GlobalCommand(
    id: "search",
    label: "Search",
    description: "Find and open anything.",
    keys: EditableKeys([KeyChord(LogicalKeyboardKey.keyK, primary: true)]),
    reach: CommandReach.everywhere,
  );
  static const showShortcuts = ModeCommand(
    mode: CommandMode.normal,
    id: "show_shortcuts",
    label: "Keyboard shortcuts",
    description: "Open this overview of all keyboard shortcuts.",
    keys: EditableKeys([
      KeyChord(LogicalKeyboardKey.question, optionalShift: true),
    ]),
    repeats: false,
  );
  static const realmChanges = ModeCommand(
    mode: CommandMode.normal,
    id: "realm_changes",
    label: "Changes",
    description: "See what changed in your realm, and publish it.",
    keys: EditableKeys([KeyChord(LogicalKeyboardKey.keyP, shift: true)]),
    repeats: false,
  );
  static const undo = ModeCommand(
    mode: CommandMode.normal,
    id: "realm_undo",
    label: "Undo",
    description: "Take back your last saved change in this realm.",
    keys: EditableKeys([KeyChord(LogicalKeyboardKey.keyZ, primary: true)]),
    repeats: false,
  );
  static const redo = ModeCommand(
    mode: CommandMode.normal,
    id: "realm_redo",
    label: "Redo",
    description: "Apply the change you just took back.",
    keys: EditableKeys([
      KeyChord(LogicalKeyboardKey.keyZ, primary: true, shift: true),
    ]),
    repeats: false,
  );
  static const choosePlayer = ModeCommand(
    mode: CommandMode.normal,
    id: "choose_player",
    label: "Choose player",
    description: "Choose the player your actions are for.",
    keys: EditableKeys([KeyChord(LogicalKeyboardKey.keyT, shift: true)]),
    repeats: false,
  );
  static const followPlayer = ModeCommand(
    mode: CommandMode.normal,
    id: "follow_player",
    label: "Follow player",
    description: "Start or stop following the chosen player.",
    keys: EditableKeys([KeyChord(LogicalKeyboardKey.keyF, shift: true)]),
    repeats: false,
    reach: CommandReach.page,
  );

  static const group = CommandGroup("Anywhere", Icons.public_rounded, [
    search,
    showShortcuts,
    realmChanges,
    undo,
    redo,
    choosePlayer,
    followPlayer,
  ]);
}

/// Commands for the item the user is on.
abstract final class ItemCommands {
  static const activate = ItemCommand(
    id: "activate",
    label: "Activate",
    description: "Press the button, select the item or start typing.",
    keys: FixedKeys([
      KeyChord(LogicalKeyboardKey.enter),
      KeyChord(LogicalKeyboardKey.space),
    ]),
    intent: CommandFlutterIntent<ActivateIntent>(ActivateIntent()),
  );
  static const mainAction = ItemCommand(
    id: "main_action",
    label: "Main action",
    description:
        "Do the most likely thing here: open the item, accept the request, "
        "confirm the question or publish.",
    keys: EditableKeys([KeyChord(LogicalKeyboardKey.enter, primary: true)]),
    repeats: false,
  );
  static const create = ItemCommand(
    id: "create",
    label: "New",
    description: "Create a new item in the list you are in.",
    keys: EditableKeys([KeyChord(LogicalKeyboardKey.keyN)]),
    repeats: false,
    reach: CommandReach.page,
  );
  static const delete = ItemCommand(
    id: "delete",
    label: "Delete",
    description:
        "Delete, remove or decline the item. "
        "Hold it down where that cannot be undone.",
    keys: EditableKeys([
      KeyChord(LogicalKeyboardKey.delete),
      KeyChord(LogicalKeyboardKey.backspace),
      KeyChord(LogicalKeyboardKey.keyD),
      KeyChord(LogicalKeyboardKey.keyX),
    ]),
  );
  static const unlink = ItemCommand(
    id: "unlink",
    label: "Unlink",
    description: "Disconnect the item from its host without deleting it.",
    keys: EditableKeys([KeyChord(LogicalKeyboardKey.backspace, primary: true)]),
  );
  static const copy = ItemCommand(
    id: "copy",
    label: "Copy",
    description: "Copy the value or the code.",
    keys: EditableKeys([KeyChord(LogicalKeyboardKey.keyC, primary: true)]),
  );
  static const showDetails = ItemCommand(
    id: "show_details",
    label: "Show details",
    description: "Open or close the extra details of the item.",
    keys: EditableKeys([KeyChord(LogicalKeyboardKey.keyE)]),
  );
  static const openMenu = ItemCommand(
    id: "open_menu",
    label: "Open menu",
    description: "Open the menu of the item.",
    keys: EditableKeys([
      KeyChord(LogicalKeyboardKey.contextMenu),
      KeyChord(LogicalKeyboardKey.f10, shift: true),
    ]),
  );
  static const addToSelection = ItemCommand(
    id: "add_to_selection",
    label: "Add to selection",
    description: "Select this item too and keep the others selected.",
    place: CommandPlace.board,
    keys: EditableKeys([
      KeyChord(LogicalKeyboardKey.enter, shift: true),
      KeyChord(LogicalKeyboardKey.space, shift: true),
    ]),
  );
  static const selectAll = ItemCommand(
    id: "select_all",
    label: "Select all",
    description: "Select everything in the list.",
    place: CommandPlace.list,
    keys: EditableKeys([KeyChord(LogicalKeyboardKey.keyA, primary: true)]),
  );

  static const group = CommandGroup(
    "The item you are on",
    Icons.ads_click_rounded,
    [
      activate,
      mainAction,
      create,
      delete,
      unlink,
      copy,
      showDetails,
      openMenu,
      addToSelection,
      selectAll,
    ],
  );
}

/// Commands for pages and timelines.
abstract final class BoardCommands {
  static const move = EnterModeCommand(
    mode: CommandMode.move,
    id: "move_mode",
    label: "Move mode",
    description: "Start moving the selected items with the direction keys.",
    keys: EditableKeys([KeyChord(LogicalKeyboardKey.keyM, shift: true)]),
  );
  static const moveItems = ModeCommand(
    mode: CommandMode.move,
    id: "move_items",
    label: "Move",
    description: "Move the selected items one step.",
    keys: DirectionKeys(optionalShift: true),
  );
  static const resize = EnterModeCommand(
    mode: CommandMode.resize,
    id: "resize_mode",
    label: "Resize mode",
    description:
        "Start making the selected items bigger or smaller with the "
        "direction keys.",
    keys: EditableKeys([KeyChord(LogicalKeyboardKey.keyR, shift: true)]),
  );
  static const resizeFromStart = EnterModeCommand(
    mode: CommandMode.resize,
    place: CommandPlace.timeline,
    id: "resize_from_start",
    label: "Resize from the start",
    description: "Start changing where the selected items begin.",
    keys: EditableKeys([KeyChord(LogicalKeyboardKey.keyS, shift: true)]),
  );
  static const resizeItems = ModeCommand(
    mode: CommandMode.resize,
    id: "resize_items",
    label: "Resize",
    description: "Make the selected items one step bigger or smaller.",
    keys: DirectionKeys(optionalShift: true),
  );
  static const slideTimeline = ItemCommand(
    place: CommandPlace.timeline,
    id: "slide_timeline",
    label: "Slide the timeline",
    description: "Look at another part of the timeline.",
    keys: DirectionKeys(alt: true, optionalShift: true),
    reach: CommandReach.page,
  );
  static const zoomIn = ItemCommand(
    id: "zoom_in",
    label: "Zoom in",
    description: "Look closer.",
    keys: EditableKeys(
      [KeyChord(LogicalKeyboardKey.equal), KeyChord(LogicalKeyboardKey.add)],
      alsoWith: {HeldKey.shift, HeldKey.primary},
    ),
    reach: CommandReach.page,
  );
  static const zoomOut = ItemCommand(
    id: "zoom_out",
    label: "Zoom out",
    description: "See more at once.",
    keys: EditableKeys(
      [KeyChord(LogicalKeyboardKey.minus)],
      alsoWith: {HeldKey.shift, HeldKey.primary},
    ),
    reach: CommandReach.page,
  );
  static const zoomReset = ItemCommand(
    id: "zoom_reset",
    label: "Reset zoom",
    description: "Go back to the normal size and center the view.",
    keys: EditableKeys(
      [KeyChord(LogicalKeyboardKey.digit0)],
      alsoWith: {HeldKey.primary},
    ),
    reach: CommandReach.page,
  );

  static const group = CommandGroup(
    "Pages and timelines",
    Icons.view_timeline_outlined,
    [
      move,
      moveItems,
      resize,
      resizeFromStart,
      resizeItems,
      slideTimeline,
      zoomIn,
      zoomOut,
      zoomReset,
    ],
  );
}

/// Commands that move the focus.
abstract final class NavigationCommands {
  static const goLeft = DirectionCommand(
    direction: TraversalDirection.left,
    id: "go_left",
    label: "Left",
    description: "The key for left, wherever a direction is asked.",
    keys: EditableKeys(
      [KeyChord(LogicalKeyboardKey.keyH)],
      always: [KeyChord(LogicalKeyboardKey.arrowLeft)],
    ),
  );
  static const goDown = DirectionCommand(
    direction: TraversalDirection.down,
    id: "go_down",
    label: "Down",
    description: "The key for down, wherever a direction is asked.",
    keys: EditableKeys(
      [KeyChord(LogicalKeyboardKey.keyJ)],
      always: [KeyChord(LogicalKeyboardKey.arrowDown)],
    ),
  );
  static const goUp = DirectionCommand(
    direction: TraversalDirection.up,
    id: "go_up",
    label: "Up",
    description: "The key for up, wherever a direction is asked.",
    keys: EditableKeys(
      [KeyChord(LogicalKeyboardKey.keyK)],
      always: [KeyChord(LogicalKeyboardKey.arrowUp)],
    ),
  );
  static const goRight = DirectionCommand(
    direction: TraversalDirection.right,
    id: "go_right",
    label: "Right",
    description: "The key for right, wherever a direction is asked.",
    keys: EditableKeys(
      [KeyChord(LogicalKeyboardKey.keyL)],
      always: [KeyChord(LogicalKeyboardKey.arrowRight)],
    ),
  );
  static const moveFocus = ModeCommand(
    mode: CommandMode.normal,
    id: "move_focus",
    label: "Switch focus",
    description: "Go to the nearest control in that direction.",
    keys: DirectionKeys(),
  );
  static const switchPane = GlobalCommand(
    id: "switch_pane",
    label: "Switch panes",
    description: "Go to the next part of the screen in that direction.",
    keys: DirectionKeys(control: true),
  );
  static const next = GlobalCommand(
    id: "next",
    label: "Next",
    description: "Go to the next control, result or suggestion.",
    keys: EditableKeys(
      [KeyChord(LogicalKeyboardKey.keyN, control: true)],
      always: [KeyChord(LogicalKeyboardKey.tab)],
    ),
    intent: CommandFlutterIntent<NextFocusIntent>(NextFocusIntent()),
  );
  static const previous = GlobalCommand(
    id: "previous",
    label: "Previous",
    description: "Go to the previous control, result or suggestion.",
    keys: EditableKeys(
      [KeyChord(LogicalKeyboardKey.keyP, control: true)],
      always: [KeyChord(LogicalKeyboardKey.tab, shift: true)],
    ),
    intent: CommandFlutterIntent<PreviousFocusIntent>(PreviousFocusIntent()),
  );
  static const pageUp = GlobalCommand(
    id: "page_up",
    label: "Page up",
    description: "Scroll one screen up.",
    keys: EditableKeys(
      [KeyChord(LogicalKeyboardKey.keyU, primary: true)],
      always: [KeyChord(LogicalKeyboardKey.pageUp)],
    ),
    intent: CommandFlutterIntent<ScrollIntent>(
      ScrollIntent(direction: AxisDirection.up, type: ScrollIncrementType.page),
    ),
  );
  static const pageDown = GlobalCommand(
    id: "page_down",
    label: "Page down",
    description: "Scroll one screen down.",
    keys: EditableKeys(
      [KeyChord(LogicalKeyboardKey.keyD, primary: true)],
      always: [KeyChord(LogicalKeyboardKey.pageDown)],
    ),
    intent: CommandFlutterIntent<ScrollIntent>(
      ScrollIntent(
        direction: AxisDirection.down,
        type: ScrollIncrementType.page,
      ),
    ),
  );
  static const dismiss = GlobalCommand(
    id: "dismiss",
    label: "Close",
    description: "Close what is open, or clear the selection.",
    keys: FixedKeys([KeyChord(LogicalKeyboardKey.escape)]),
    intent: CommandFlutterIntent<DismissIntent>(DismissIntent()),
  );

  /// Has no Flutter intent on purpose: a page route answers [DismissIntent]
  /// with a disabled action of its own, which would swallow the key.
  static const leaveMode = GlobalCommand(
    id: "leave_mode",
    label: "Normal mode",
    description: "Stop typing, moving or resizing.",
    keys: FixedKeys([KeyChord(LogicalKeyboardKey.escape)]),
    reach: CommandReach.mode,
  );

  static const group = CommandGroup("Moving around", Icons.open_with_rounded, [
    goLeft,
    goDown,
    goUp,
    goRight,
    moveFocus,
    switchPane,
    next,
    previous,
    pageUp,
    pageDown,
    dismiss,
    leaveMode,
  ]);
}

/// Commands for the edge of a side panel.
abstract final class SidePanelCommands {
  static const moveEdgeLeft = ItemCommand(
    place: CommandPlace.sidePanel,
    id: "move_edge_left",
    label: "Move edge left",
    description: "Move the edge of the side panel you are in to the left.",
    keys: EditableKeys(
      [KeyChord(LogicalKeyboardKey.comma)],
      alsoWith: {HeldKey.shift},
    ),
    reach: CommandReach.page,
  );
  static const moveEdgeRight = ItemCommand(
    place: CommandPlace.sidePanel,
    id: "move_edge_right",
    label: "Move edge right",
    description: "Move the edge of the side panel you are in to the right.",
    keys: EditableKeys(
      [KeyChord(LogicalKeyboardKey.period)],
      alsoWith: {HeldKey.shift},
    ),
    reach: CommandReach.page,
  );
  static const normalSize = ItemCommand(
    place: CommandPlace.sidePanel,
    id: "normal_size",
    label: "Normal size",
    description: "Give the side panel you are in its normal size back.",
    keys: EditableKeys([KeyChord(LogicalKeyboardKey.slash)]),
    reach: CommandReach.page,
  );

  static const group = CommandGroup(
    "Side panels",
    Icons.view_sidebar_outlined,
    [moveEdgeLeft, moveEdgeRight, normalSize],
  );
}

/// Commands for the results of a search.
abstract final class SearchCommands {
  static const highlightResult = ItemCommand(
    place: CommandPlace.search,
    id: "highlight_result",
    label: "Highlight result",
    description: "Go up or down through the results or suggestions.",
    keys: DirectionKeys(arrowsOnly: true, axis: Axis.vertical),
  );
  static const useResult = ItemCommand(
    place: CommandPlace.search,
    id: "use_result",
    label: "Use result",
    description: "Open or fill in the highlighted result.",
    keys: FixedKeys([KeyChord(LogicalKeyboardKey.enter)]),
  );
  static const selectResult = ItemCommand(
    place: CommandPlace.search,
    id: "select_result",
    label: "Select result",
    description: "Select or deselect the highlighted result.",
    keys: FixedKeys([KeyChord(LogicalKeyboardKey.space)]),
  );
  static const openResult = ItemCommand(
    place: CommandPlace.search,
    id: "open_result",
    label: "Open result",
    description: "Open the first, second or a later search result.",
    keys: NumberKeys(primary: true),
  );
  static const showActions = ItemCommand(
    place: CommandPlace.search,
    id: "show_actions",
    label: "Show actions",
    description: "Show what else can be done with the highlighted result.",
    keys: FixedKeys([KeyChord(LogicalKeyboardKey.tab)]),
  );
  static const showNewOrder = ItemCommand(
    place: CommandPlace.search,
    id: "show_new_order",
    label: "Show new order",
    description: "Put the results in the order they have now.",
    keys: EditableKeys([KeyChord(LogicalKeyboardKey.enter, shift: true)]),
  );

  static const group = CommandGroup("Search", Icons.search_rounded, [
    highlightResult,
    useResult,
    selectResult,
    openResult,
    showActions,
    showNewOrder,
  ]);
}

/// Commands for fields, lists and everything else that holds a value.
abstract final class FieldCommands {
  static const suggestFormula = ModeCommand(
    mode: CommandMode.typing,
    id: "formula_completion_ask",
    label: "Suggest",
    description: "Show what the formula can use at the caret.",
    keys: EditableKeys([KeyChord(LogicalKeyboardKey.space, control: true)]),
    repeats: false,
  );
  static const explainFormula = ModeCommand(
    mode: CommandMode.typing,
    id: "formula_explain",
    label: "Explain",
    description: "Explain the part of the formula at the caret.",
    keys: EditableKeys([KeyChord(LogicalKeyboardKey.keyI, control: true)]),
    repeats: false,
  );
  static const eraseBefore = ModeCommand(
    mode: CommandMode.typing,
    id: "erase_before",
    label: "Erase",
    description:
        "Take out the chosen item you are on or right after, or the last digit "
        "you typed.",
    keys: FixedKeys([
      KeyChord(LogicalKeyboardKey.backspace),
      KeyChord(LogicalKeyboardKey.delete),
    ]),
  );
  static const togglePicker = ItemCommand(
    place: CommandPlace.picker,
    id: "toggle_picker",
    label: "Open picker",
    description: "Open or close the color or date picker.",
    keys: EditableKeys([KeyChord(LogicalKeyboardKey.keyP)]),
  );
  static const favoriteColor = ItemCommand(
    place: CommandPlace.picker,
    id: "favorite_color",
    label: "Favorite color",
    description: "Keep this color, or remove it from your favorites.",
    keys: EditableKeys([KeyChord(LogicalKeyboardKey.keyF)]),
  );
  static const chooseColorFormat = ItemCommand(
    place: CommandPlace.picker,
    id: "choose_color_format",
    label: "Choose color format",
    description: "Show the color as HEX, RGB or HSL.",
    keys: NumberKeys(primary: true, count: 3),
  );
  static const choosePreset = ItemCommand(
    place: CommandPlace.field,
    id: "choose_preset",
    label: "Choose preset",
    description: "Fill in the first, second or a later suggested value.",
    keys: NumberKeys(count: 4),
  );
  static const moveEarlier = ItemCommand(
    place: CommandPlace.list,
    id: "move_earlier",
    label: "Move earlier",
    description: "Move the item one place up in its list.",
    keys: EditableKeys([KeyChord(LogicalKeyboardKey.arrowUp, alt: true)]),
  );
  static const moveLater = ItemCommand(
    place: CommandPlace.list,
    id: "move_later",
    label: "Move later",
    description: "Move the item one place down in its list.",
    keys: EditableKeys([KeyChord(LogicalKeyboardKey.arrowDown, alt: true)]),
  );
  static const discardEdit = GlobalCommand(
    id: "discard_edit",
    label: "Discard edit",
    description: "Leave the field and throw away what you typed.",
    keys: EditableKeys([KeyChord(LogicalKeyboardKey.escape, primary: true)]),
    intent: CommandFlutterIntent<CancelIntent>(CancelIntent()),
  );
  static const changeValue = ItemCommand(
    id: "change_value",
    label: "Change value",
    description:
        "Change the value or panel size you are on, or move the day, color or "
        "knob you are in.",
    keys: DirectionKeys(optionalShift: true),
  );
  static const changeFinely = ItemCommand(
    id: "change_finely",
    label: "Change finely",
    description: "Move the knob you are in by the smallest step.",
    keys: DirectionKeys(control: true),
  );
  static const walkChoices = ItemCommand(
    id: "walk_choices",
    label: "Go through choices",
    description:
        "Go through a menu, or over the items you chose before the text you "
        "type.",
    keys: DirectionKeys(arrowsOnly: true, optionalShift: true),
  );
  static const stepNumber = ItemCommand(
    place: CommandPlace.field,
    id: "step_number",
    label: "Raise or lower number",
    description: "Make the number you are typing one higher or lower.",
    keys: DirectionKeys(
      arrowsOnly: true,
      optionalShift: true,
      axis: Axis.vertical,
    ),
  );
  static const bigStepUp = ItemCommand(
    place: CommandPlace.field,
    id: "big_step_up",
    label: "Big step up",
    description: "Raise the value a lot, or go one month back.",
    keys: FixedKeys([KeyChord(LogicalKeyboardKey.pageUp, optionalShift: true)]),
  );
  static const bigStepDown = ItemCommand(
    place: CommandPlace.field,
    id: "big_step_down",
    label: "Big step down",
    description: "Lower the value a lot, or go one month ahead.",
    keys: FixedKeys([
      KeyChord(LogicalKeyboardKey.pageDown, optionalShift: true),
    ]),
  );
  static const first = ItemCommand(
    place: CommandPlace.field,
    id: "first",
    label: "First",
    description: "Go to the lowest value or the first choice.",
    keys: FixedKeys([KeyChord(LogicalKeyboardKey.home)]),
  );
  static const last = ItemCommand(
    place: CommandPlace.field,
    id: "last",
    label: "Last",
    description: "Go to the highest value or the last choice.",
    keys: FixedKeys([KeyChord(LogicalKeyboardKey.end)]),
  );

  static const group = CommandGroup("Fields and lists", Icons.edit_outlined, [
    suggestFormula,
    explainFormula,
    eraseBefore,
    togglePicker,
    favoriteColor,
    chooseColorFormat,
    choosePreset,
    moveEarlier,
    moveLater,
    discardEdit,
    changeValue,
    changeFinely,
    walkChoices,
    stepNumber,
    bigStepUp,
    bigStepDown,
    first,
    last,
  ]);
}

/// Keys that change what another key or a click does.
abstract final class HeldCommands {
  static const biggerSteps = HeldCommand(
    key: HeldKey.shift,
    id: "bigger_steps",
    label: "Bigger steps",
    description:
        "Hold it while changing a value, or on a timeline or panel edge.",
  );
  static const selectMore = HeldCommand(
    key: HeldKey.shift,
    id: "select_more",
    label: "Select more",
    description: "Hold it while clicking to keep the others selected.",
  );
  static const zoomWithWheel = HeldCommand(
    key: HeldKey.primary,
    id: "zoom_with_wheel",
    label: "Zoom with the wheel",
    description: "Hold it while scrolling a timeline to zoom.",
  );

  static const group = CommandGroup(
    "While you hold",
    Icons.back_hand_outlined,
    [biggerSteps, selectMore, zoomWithWheel],
  );
}

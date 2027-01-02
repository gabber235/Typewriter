import "package:typewriter_panel/typewriter_panel.dart";

/// Every command of the panel, where a person looks for it in the overview: by
/// what they are doing, with a section for keys that only work there.
///
/// A command that is missing here has no keys. The command list test also
/// fails on commands nobody uses, so remove one here with its last use.
const commandGroups = [
  CommandGroup(
    title: "Getting around",
    subtitle: "Move between buttons, fields and different parts of the screen.",
    icon: Icons.open_with_rounded,
    sections: [
      CommandSection([
        ItemCommands.activate,
        NavigationCommands.next,
        NavigationCommands.previous,
        NavigationCommands.moveFocus,
        NavigationCommands.switchPane,
        NavigationCommands.dismiss,
        NavigationCommands.leaveMode,
        NavigationCommands.pageDown,
        NavigationCommands.pageUp,
        GeneralCommands.showShortcuts,
      ]),
      CommandSection([
        PlaceCommands.back,
        PlaceCommands.forward,
        PlaceCommands.up,
        PlaceCommands.recent,
      ], title: "Between books and pages"),
      CommandSection([
        ...PlaceCommands.numbers,
        ...PlaceCommands.pins,
        PlaceCommands.board,
      ], title: "Pinned places"),
      CommandSection([
        NavigationCommands.openOrganization,
      ], title: "Your organizations"),
      CommandSection([
        NavigationCommands.goLeft,
        NavigationCommands.goDown,
        NavigationCommands.goUp,
        NavigationCommands.goRight,
      ], title: "Direction keys"),
    ],
  ),
  CommandGroup(
    title: "Search",
    subtitle:
        "Find something in the panel or choose from a list of suggestions.",
    icon: Icons.search_rounded,
    sections: [
      CommandSection([GeneralCommands.search]),
      CommandSection([
        SearchCommands.highlightResult,
        SearchCommands.useResult,
      ], title: "Results and suggestions"),
      CommandSection([
        SearchCommands.openResult,
        SearchCommands.showActions,
        SearchCommands.selectResult,
        SearchCommands.showNewOrder,
      ], title: "Search results"),
      CommandSection([
        SearchCommands.completeFilter,
        SearchCommands.removeFilter,
      ], title: "Filters"),
    ],
  ),
  CommandGroup(
    title: "Items and lists",
    subtitle: "Work with one item or select several to change them together.",
    icon: Icons.checklist_rounded,
    sections: [
      CommandSection([
        ItemCommands.mainAction,
        ItemCommands.openMenu,
        ItemCommands.create,
        ItemCommands.copy,
        ItemCommands.duplicate,
        ItemCommands.delete,
        ItemCommands.unlink,
      ]),
      CommandSection([
        HeldCommands.selectRange,
        HeldCommands.selectOne,
        ItemCommands.extendSelection,
        ItemCommands.addToSelection,
        ItemCommands.selectAll,
      ], title: "Selecting items"),
      CommandSection([
        FieldCommands.moveEarlier,
        FieldCommands.moveLater,
      ], title: "Working in a list"),
      CommandSection([
        OutlineCommands.filter,
        OutlineCommands.rename,
        OutlineCommands.moveTo,
        OutlineCommands.closeAll,
      ], title: "The pages of a book"),
    ],
  ),
  CommandGroup(
    title: "Your realm",
    subtitle: "Review your work or connect the editor to a player in the game.",
    icon: Icons.public_rounded,
    sections: [
      CommandSection([
        GeneralCommands.undo,
        GeneralCommands.redo,
        GeneralCommands.realmChanges,
      ], title: "Changes"),
      CommandSection([
        GeneralCommands.choosePlayer,
        GeneralCommands.followPlayer,
        GeneralCommands.clearXRay,
      ], title: "Players"),
      CommandSection([
        ReplayCommands.step,
        ReplayCommands.play,
        ReplayCommands.again,
      ], title: "Replaying what happened"),
    ],
  ),
  CommandGroup(
    title: "Graphs and timelines",
    subtitle:
        "Arrange items on a graph or change when things happen on a timeline.",
    icon: Icons.view_timeline_outlined,
    sections: [
      CommandSection([
        BoardCommands.zoomIn,
        BoardCommands.zoomOut,
        BoardCommands.showAll,
        BoardCommands.showSelection,
        BoardCommands.followLine,
        BoardCommands.followLineBack,
        HeldCommands.moveView,
      ], title: "Changing the view"),
      CommandSection([
        BoardCommands.move,
        BoardCommands.moveItems,
        BoardCommands.tidyUp,
        BoardCommands.surround,
        HeldCommands.addWithBox,
      ], title: "Moving items"),
      CommandSection([
        BoardCommands.resize,
        BoardCommands.resizeFromStart,
        BoardCommands.resizeItems,
        BoardCommands.resizeBoth,
        HeldCommands.bothEdges,
      ], title: "Resizing items"),
      CommandSection([
        HeldCommands.withoutSnapping,
        BoardCommands.slideTimeline,
        HeldCommands.zoomWithWheel,
      ], title: "Exploring a timeline"),
      CommandSection([
        BoardCommands.tallerTracks,
        BoardCommands.lowerTracks,
        BoardCommands.normalTracks,
        BoardCommands.tallerTrack,
        BoardCommands.lowerTrack,
        BoardCommands.normalTrack,
        HeldCommands.sizeWithWheel,
      ], title: "Sizing tracks"),
    ],
  ),
  CommandGroup(
    title: "Fields and formulas",
    subtitle: "Use these while entering a value, choosing an option or writing a formula.",
    icon: Icons.edit_outlined,
    sections: [
      CommandSection([
        FieldCommands.changeValue,
        FieldCommands.stepNumber,
        FieldCommands.walkChoices,
        FieldCommands.eraseBefore,
        FieldCommands.discardEdit,
      ], title: "Entering values"),
      CommandSection([
        HeldCommands.biggerSteps,
        FieldCommands.bigStepUp,
        FieldCommands.bigStepDown,
        FieldCommands.first,
        FieldCommands.last,
      ], title: "Larger steps and limits"),
      CommandSection([
        FieldCommands.suggestFormula,
        FieldCommands.explainFormula,
        FieldCommands.fixFormula,
        FieldCommands.switchFormula,
        FieldCommands.openFormula,
        FieldCommands.explainField,
        FieldCommands.findInFormula,
        FieldCommands.commentFormula,
        FieldCommands.widenSelection,
      ], title: "Writing a formula"),
    ],
  ),
  CommandGroup(
    title: "Colors and dates",
    subtitle: "Use these when a field lets you pick a color or date.",
    icon: Icons.palette_outlined,
    sections: [
      CommandSection([FieldCommands.togglePicker]),
      CommandSection([
        FieldCommands.favoriteColor,
        FieldCommands.chooseColorFormat,
        FieldCommands.changeFinely,
      ], title: "Choosing a color"),
    ],
  ),
  CommandGroup(
    title: "Side panels",
    subtitle:
        "Adjust the width of the sidebar or inspector while working in it.",
    icon: Icons.view_sidebar_outlined,
    sections: [
      CommandSection([
        SidePanelCommands.findField,
        SidePanelCommands.moveEdgeLeft,
        SidePanelCommands.moveEdgeRight,
        SidePanelCommands.normalSize,
      ]),
    ],
  ),
];

/// The commands of all [commandGroups].
final allCommands = List<Command>.unmodifiable(
  commandGroups.expand((group) => group.commands),
);

/// Commands that work wherever the user is.
abstract final class GeneralCommands {
  static const search = GlobalCommand(
    id: "search",
    label: "Open search",
    description: "Start typing to find something in the panel.",
    keys: EditableKeys([KeyChord(LogicalKeyboardKey.keyK, primary: true)]),
    reach: CommandReach.everywhere,
  );
  static const showShortcuts = ModeCommand(
    mode: CommandMode.normal,
    id: "show_shortcuts",
    label: "Show keyboard shortcuts",
    description: "Open this overview to look up or change a shortcut.",
    keys: EditableKeys([
      KeyChord(LogicalKeyboardKey.question, optionalShift: true),
    ]),
    repeats: false,
  );
  static const realmChanges = ModeCommand(
    mode: CommandMode.normal,
    id: "realm_changes",
    label: "Review changes",
    description: "See what changed and fix any problems before you publish.",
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
    description: "Restore the last change you undid in this realm.",
    keys: EditableKeys([
      KeyChord(LogicalKeyboardKey.keyZ, primary: true, shift: true),
    ]),
    repeats: false,
  );
  static const choosePlayer = ModeCommand(
    mode: CommandMode.normal,
    id: "choose_player",
    label: "Choose a player",
    description: "Pick an online player to use for actions in the game.",
    keys: EditableKeys([KeyChord(LogicalKeyboardKey.keyT, shift: true)]),
    repeats: false,
  );
  static const followPlayer = ModeCommand(
    mode: CommandMode.normal,
    id: "follow_player",
    label: "Switch X-ray on or off",
    description: "Open what the chosen player selects in the game in this tab.",
    keys: EditableKeys([KeyChord(LogicalKeyboardKey.keyF, shift: true)]),
    repeats: false,
    reach: CommandReach.page,
  );
  static const clearXRay = ModeCommand(
    mode: CommandMode.normal,
    id: "clear_x_ray",
    label: "Clear what happened",
    description: "Take the outlines of the X-ray off this page and wait for something new.",
    keys: EditableKeys([KeyChord(LogicalKeyboardKey.keyX, shift: true)]),
    repeats: false,
    reach: CommandReach.page,
  );
}

/// Commands for the bar of a replay.
abstract final class ReplayCommands {
  static const step = ItemCommand(
    place: CommandPlace.replay,
    id: "replay_step",
    label: "Go from event to event",
    description: "Look at what happened just before or after this moment.",
    keys: DirectionKeys(),
    reach: CommandReach.page,
  );
  static const play = ItemCommand(
    place: CommandPlace.replay,
    id: "replay_play",
    label: "Play or pause",
    description: "Let a replay go on by itself, or hold it where it is.",
    keys: FixedKeys([KeyChord(LogicalKeyboardKey.space)]),
    repeats: false,
    reach: CommandReach.page,
  );
  static const again = ItemCommand(
    place: CommandPlace.replay,
    id: "replay_again",
    label: "Go to the newest run",
    description: "Look at what happened again while a replay was open.",
    keys: FixedKeys([KeyChord(LogicalKeyboardKey.keyR)]),
    repeats: false,
    reach: CommandReach.page,
  );
}

/// Commands for the item the user is on.
abstract final class ItemCommands {
  static const activate = ItemCommand(
    id: "activate",
    label: "Press or select",
    description: "Press a button, select an item or start typing in a field.",
    keys: FixedKeys([
      KeyChord(LogicalKeyboardKey.enter),
      KeyChord(LogicalKeyboardKey.space),
    ]),
    intent: CommandFlutterIntent<ActivateIntent>(ActivateIntent()),
  );
  static const mainAction = ItemCommand(
    id: "main_action",
    label: "Use main action",
    description: "Open an item, accept a request or confirm a dialog.",
    keys: EditableKeys([KeyChord(LogicalKeyboardKey.enter, primary: true)]),
    repeats: false,
  );
  static const create = ItemCommand(
    id: "create",
    label: "Create item",
    description: "Add something new to the page or list you have open.",
    keys: EditableKeys([KeyChord(LogicalKeyboardKey.keyN)]),
    repeats: false,
    reach: CommandReach.page,
  );
  static const duplicate = ItemCommand(
    id: "duplicate",
    label: "Duplicate",
    description: "Make a copy of the item or your selection in the same place.",
    keys: EditableKeys([KeyChord(LogicalKeyboardKey.keyD, shift: true)]),
    repeats: false,
  );
  static const delete = ItemCommand(
    id: "delete",
    label: "Delete or remove",
    description:
        "Remove an item or decline a request, holding the key if asked.",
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
    description: "Disconnect the selected items without deleting them.",
    keys: EditableKeys([KeyChord(LogicalKeyboardKey.backspace, primary: true)]),
  );
  static const copy = ItemCommand(
    id: "copy",
    label: "Copy",
    description: "Copy a field value or invite link to the clipboard.",
    keys: EditableKeys([KeyChord(LogicalKeyboardKey.keyC, primary: true)]),
  );
  static const openMenu = ItemCommand(
    id: "open_menu",
    label: "Open item menu",
    description: "See the actions available for this item or your selection.",
    keys: EditableKeys([
      KeyChord(LogicalKeyboardKey.contextMenu),
      KeyChord(LogicalKeyboardKey.f10, shift: true),
    ]),
  );
  static const extendSelection = ModeCommand(
    mode: CommandMode.normal,
    id: "extend_selection",
    label: "Select more or fewer",
    description:
        "Move and take every item on the way along. Go back to let go of them.",
    keys: DirectionKeys(shift: true),
    reach: CommandReach.item,
  );
  static const addToSelection = ItemCommand(
    id: "add_to_selection",
    label: "Add or remove one",
    description: "Add this item to your selection, or take it out again.",
    place: CommandPlace.board,
    keys: EditableKeys([
      KeyChord(LogicalKeyboardKey.enter, shift: true),
      KeyChord(LogicalKeyboardKey.space, shift: true),
    ]),
  );
  static const selectAll = ItemCommand(
    id: "select_all",
    label: "Select all",
    description:
        "Select this group. Press it once more for every group in the list.",
    place: CommandPlace.list,
    keys: EditableKeys([KeyChord(LogicalKeyboardKey.keyA, primary: true)]),
  );
}

/// Commands that go from one book or page to another.
abstract final class PlaceCommands {
  static const back = ItemCommand(
    id: "place_back",
    label: "Back to where you were",
    description: "Open the book or page you had open before this one.",
    keys: EditableKeys([KeyChord(LogicalKeyboardKey.bracketLeft)]),
    reach: CommandReach.page,
  );
  static const forward = ItemCommand(
    id: "place_forward",
    label: "Forward again",
    description: "Return to the book or page you went back from.",
    keys: EditableKeys([KeyChord(LogicalKeyboardKey.bracketRight)]),
    reach: CommandReach.page,
  );
  static const up = ItemCommand(
    id: "place_up",
    label: "Go up",
    description: "Go from a page to its book and from a book to the library.",
    keys: EditableKeys([KeyChord(LogicalKeyboardKey.keyU)]),
    repeats: false,
    reach: CommandReach.page,
  );
  static const recent = ItemCommand(
    id: "place_recent",
    label: "Open something recent",
    description: "Choose from the books and pages you opened last.",
    keys: EditableKeys([KeyChord(LogicalKeyboardKey.keyE)]),
    repeats: false,
    reach: CommandReach.page,
  );

  static const board = ItemCommand(
    id: "place_board",
    label: "Show pinned places",
    description: "See what each pinned place looks like, and go to one.",
    keys: EditableKeys([KeyChord(LogicalKeyboardKey.keyB)]),
    repeats: false,
    reach: CommandReach.page,
  );

  /// Goes to a pinned place at once, one command for each.
  static const numbers = [
    ItemCommand(
      id: "place_1",
      label: "Go to pinned place 1",
      description: "Open your first place. Press it again to go back.",
      place: CommandPlace.realm,
      keys: EditableKeys([KeyChord(LogicalKeyboardKey.digit1)]),
      repeats: false,
      reach: CommandReach.page,
    ),
    ItemCommand(
      id: "place_2",
      label: "Go to pinned place 2",
      description: "Open your second place. Press it again to go back.",
      place: CommandPlace.realm,
      keys: EditableKeys([KeyChord(LogicalKeyboardKey.digit2)]),
      repeats: false,
      reach: CommandReach.page,
    ),
    ItemCommand(
      id: "place_3",
      label: "Go to pinned place 3",
      description: "Open your third place. Press it again to go back.",
      place: CommandPlace.realm,
      keys: EditableKeys([KeyChord(LogicalKeyboardKey.digit3)]),
      repeats: false,
      reach: CommandReach.page,
    ),
    ItemCommand(
      id: "place_4",
      label: "Go to pinned place 4",
      description: "Open your fourth place. Press it again to go back.",
      place: CommandPlace.realm,
      keys: EditableKeys([KeyChord(LogicalKeyboardKey.digit4)]),
      repeats: false,
      reach: CommandReach.page,
    ),
    ItemCommand(
      id: "place_5",
      label: "Go to pinned place 5",
      description: "Open your fifth place. Press it again to go back.",
      place: CommandPlace.realm,
      keys: EditableKeys([KeyChord(LogicalKeyboardKey.digit5)]),
      repeats: false,
      reach: CommandReach.page,
    ),
    ItemCommand(
      id: "place_6",
      label: "Go to pinned place 6",
      description: "Open your sixth place. Press it again to go back.",
      place: CommandPlace.realm,
      keys: EditableKeys([KeyChord(LogicalKeyboardKey.digit6)]),
      repeats: false,
      reach: CommandReach.page,
    ),
    ItemCommand(
      id: "place_7",
      label: "Go to pinned place 7",
      description: "Open your seventh place. Press it again to go back.",
      place: CommandPlace.realm,
      keys: EditableKeys([KeyChord(LogicalKeyboardKey.digit7)]),
      repeats: false,
      reach: CommandReach.page,
    ),
    ItemCommand(
      id: "place_8",
      label: "Go to pinned place 8",
      description: "Open your eighth place. Press it again to go back.",
      place: CommandPlace.realm,
      keys: EditableKeys([KeyChord(LogicalKeyboardKey.digit8)]),
      repeats: false,
      reach: CommandReach.page,
    ),
    ItemCommand(
      id: "place_9",
      label: "Go to pinned place 9",
      description: "Open your ninth place. Press it again to go back.",
      place: CommandPlace.realm,
      keys: EditableKeys([KeyChord(LogicalKeyboardKey.digit9)]),
      repeats: false,
      reach: CommandReach.page,
    ),
  ];

  /// Pins where a person is at exactly that number, one command for each.
  static const pins = [
    ItemCommand(
      id: "place_pin_1",
      label: "Pin as 1",
      description:
          "Pin what you have open or selected at 1. Again takes it away.",
      place: CommandPlace.realm,
      keys: EditableKeys([KeyChord(LogicalKeyboardKey.digit1, shift: true)]),
      repeats: false,
      reach: CommandReach.page,
    ),
    ItemCommand(
      id: "place_pin_2",
      label: "Pin as 2",
      description:
          "Pin what you have open or selected at 2. Again takes it away.",
      place: CommandPlace.realm,
      keys: EditableKeys([KeyChord(LogicalKeyboardKey.digit2, shift: true)]),
      repeats: false,
      reach: CommandReach.page,
    ),
    ItemCommand(
      id: "place_pin_3",
      label: "Pin as 3",
      description:
          "Pin what you have open or selected at 3. Again takes it away.",
      place: CommandPlace.realm,
      keys: EditableKeys([KeyChord(LogicalKeyboardKey.digit3, shift: true)]),
      repeats: false,
      reach: CommandReach.page,
    ),
    ItemCommand(
      id: "place_pin_4",
      label: "Pin as 4",
      description:
          "Pin what you have open or selected at 4. Again takes it away.",
      place: CommandPlace.realm,
      keys: EditableKeys([KeyChord(LogicalKeyboardKey.digit4, shift: true)]),
      repeats: false,
      reach: CommandReach.page,
    ),
    ItemCommand(
      id: "place_pin_5",
      label: "Pin as 5",
      description:
          "Pin what you have open or selected at 5. Again takes it away.",
      place: CommandPlace.realm,
      keys: EditableKeys([KeyChord(LogicalKeyboardKey.digit5, shift: true)]),
      repeats: false,
      reach: CommandReach.page,
    ),
    ItemCommand(
      id: "place_pin_6",
      label: "Pin as 6",
      description:
          "Pin what you have open or selected at 6. Again takes it away.",
      place: CommandPlace.realm,
      keys: EditableKeys([KeyChord(LogicalKeyboardKey.digit6, shift: true)]),
      repeats: false,
      reach: CommandReach.page,
    ),
    ItemCommand(
      id: "place_pin_7",
      label: "Pin as 7",
      description:
          "Pin what you have open or selected at 7. Again takes it away.",
      place: CommandPlace.realm,
      keys: EditableKeys([KeyChord(LogicalKeyboardKey.digit7, shift: true)]),
      repeats: false,
      reach: CommandReach.page,
    ),
    ItemCommand(
      id: "place_pin_8",
      label: "Pin as 8",
      description:
          "Pin what you have open or selected at 8. Again takes it away.",
      place: CommandPlace.realm,
      keys: EditableKeys([KeyChord(LogicalKeyboardKey.digit8, shift: true)]),
      repeats: false,
      reach: CommandReach.page,
    ),
    ItemCommand(
      id: "place_pin_9",
      label: "Pin as 9",
      description:
          "Pin what you have open or selected at 9. Again takes it away.",
      place: CommandPlace.realm,
      keys: EditableKeys([KeyChord(LogicalKeyboardKey.digit9, shift: true)]),
      repeats: false,
      reach: CommandReach.page,
    ),
  ];
}

/// Commands for the tree of a book in the sidebar.
abstract final class OutlineCommands {
  static const filter = ItemCommand(
    id: "outline_filter",
    label: "Find a page",
    description: "Type a part of a name to see only the pages that have it.",
    place: CommandPlace.outline,
    keys: EditableKeys([KeyChord(LogicalKeyboardKey.keyF)]),
    repeats: false,
  );
  static const rename = ItemCommand(
    id: "outline_rename",
    label: "Rename",
    description: "Give the page or chapter another name where it stands.",
    place: CommandPlace.outline,
    keys: EditableKeys([
      KeyChord(LogicalKeyboardKey.f2),
      KeyChord(LogicalKeyboardKey.keyR),
    ]),
    repeats: false,
  );
  static const moveTo = ItemCommand(
    id: "outline_move_to",
    label: "Move to a chapter",
    description: "Choose the chapter that takes in what you selected.",
    place: CommandPlace.outline,
    keys: EditableKeys([KeyChord(LogicalKeyboardKey.keyM)]),
    repeats: false,
  );
  static const closeAll = ItemCommand(
    id: "outline_close_all",
    label: "Close all chapters",
    description: "Leave only the chapters around the page you have open.",
    place: CommandPlace.outline,
    keys: EditableKeys([KeyChord(LogicalKeyboardKey.keyC)]),
    repeats: false,
  );
}

/// Commands for pages and timelines.
abstract final class BoardCommands {
  static const move = EnterModeCommand(
    mode: CommandMode.move,
    id: "move_mode",
    label: "Start moving",
    description:
        "Use the direction keys to move items until you finish editing.",
    keys: EditableKeys([KeyChord(LogicalKeyboardKey.keyM, shift: true)]),
  );
  static const moveItems = ModeCommand(
    mode: CommandMode.move,
    id: "move_items",
    label: "Move one step",
    description: "Move one grid space or go left or right by one frame.",
    keys: DirectionKeys(optionalShift: true),
  );
  static const resize = EnterModeCommand(
    mode: CommandMode.resize,
    id: "resize_mode",
    label: "Start resizing",
    description:
        "Change an item’s size or adjust where a timeline segment ends.",
    keys: EditableKeys([KeyChord(LogicalKeyboardKey.keyR, shift: true)]),
  );
  static const resizeFromStart = EnterModeCommand(
    mode: CommandMode.resize,
    place: CommandPlace.timeline,
    id: "resize_from_start",
    label: "Adjust start time",
    description:
        "Use left and right to change where a timeline segment begins.",
    keys: EditableKeys([KeyChord(LogicalKeyboardKey.keyS, shift: true)]),
  );
  static const resizeItems = ModeCommand(
    mode: CommandMode.resize,
    id: "resize_items",
    label: "Resize one step",
    description:
        "Change the size by one grid space or the timing by one frame.",
    keys: DirectionKeys(optionalShift: true),
  );
  static const resizeBoth = ModeCommand(
    mode: CommandMode.resize,
    id: "resize_both",
    label: "Resize both that touch",
    description:
        "Move the edge of a timeline segment together with the segment it "
        "touches.",
    keys: DirectionKeys(alt: true, optionalShift: true, axis: Axis.horizontal),
  );
  static const slideTimeline = ItemCommand(
    place: CommandPlace.timeline,
    id: "slide_timeline",
    label: "Scroll the timeline",
    description:
        "Look across tracks or move through time without moving any items.",
    keys: DirectionKeys(alt: true, optionalShift: true),
    reach: CommandReach.page,
  );
  static const tallerTracks = ItemCommand(
    place: CommandPlace.timeline,
    id: "taller_tracks",
    label: "Taller tracks",
    description: "Give all tracks of a timeline more room.",
    keys: EditableKeys([KeyChord(LogicalKeyboardKey.keyA)]),
    reach: CommandReach.page,
  );
  static const lowerTracks = ItemCommand(
    place: CommandPlace.timeline,
    id: "lower_tracks",
    label: "Lower tracks",
    description: "Fit more tracks of a timeline on screen.",
    keys: EditableKeys([KeyChord(LogicalKeyboardKey.keyA, shift: true)]),
    reach: CommandReach.page,
  );
  static const normalTracks = ItemCommand(
    place: CommandPlace.timeline,
    id: "normal_tracks",
    label: "Normal height for all tracks",
    description: "Undo every change to the height of the tracks.",
    keys: EditableKeys([KeyChord(LogicalKeyboardKey.keyO, shift: true)]),
    reach: CommandReach.page,
  );
  static const tallerTrack = ItemCommand(
    place: CommandPlace.timeline,
    id: "taller_track",
    label: "Taller track",
    description: "Give the track you are on more room.",
    keys: EditableKeys([KeyChord(LogicalKeyboardKey.keyI)]),
    reach: CommandReach.page,
  );
  static const lowerTrack = ItemCommand(
    place: CommandPlace.timeline,
    id: "lower_track",
    label: "Lower track",
    description: "Give the track you are on less room.",
    keys: EditableKeys([KeyChord(LogicalKeyboardKey.keyI, shift: true)]),
    reach: CommandReach.page,
  );
  static const normalTrack = ItemCommand(
    place: CommandPlace.timeline,
    id: "normal_track",
    label: "Normal height",
    description: "Make the track you are on as high as the others.",
    keys: EditableKeys([KeyChord(LogicalKeyboardKey.keyO)]),
    reach: CommandReach.page,
  );
  static const zoomIn = ItemCommand(
    id: "zoom_in",
    label: "Zoom in",
    description: "Make items larger so you can see more detail.",
    keys: EditableKeys(
      [KeyChord(LogicalKeyboardKey.equal), KeyChord(LogicalKeyboardKey.add)],
      alsoWith: {HeldKey.shift, HeldKey.primary},
    ),
    reach: CommandReach.page,
  );
  static const zoomOut = ItemCommand(
    id: "zoom_out",
    label: "Zoom out",
    description: "Fit more of the graph or timeline on screen.",
    keys: EditableKeys(
      [KeyChord(LogicalKeyboardKey.minus)],
      alsoWith: {HeldKey.shift, HeldKey.primary},
    ),
    reach: CommandReach.page,
  );
  static const showAll = ItemCommand(
    id: "show_all",
    label: "Show all",
    description: "Fit all of the graph or timeline on screen.",
    keys: EditableKeys(
      [KeyChord(LogicalKeyboardKey.digit0)],
      alsoWith: {HeldKey.primary},
    ),
    reach: CommandReach.page,
  );
  static const showSelection = ItemCommand(
    id: "show_selection",
    label: "Show the selection",
    description: "Go to the selected items and make them fit on screen.",
    keys: EditableKeys([KeyChord(LogicalKeyboardKey.keyS)]),
    reach: CommandReach.page,
  );
  static const followLine = ItemCommand(
    id: "follow_line",
    label: "Follow the line",
    description:
        "Go to what the line of an item leads to. Come back and press it again "
        "for its next line.",
    keys: EditableKeys([KeyChord(LogicalKeyboardKey.keyG)]),
    reach: CommandReach.page,
  );
  static const followLineBack = ItemCommand(
    id: "follow_line_back",
    label: "Go back along the line",
    description: "Return to where you came from, or go to what leads here.",
    keys: EditableKeys([KeyChord(LogicalKeyboardKey.keyG, shift: true)]),
    reach: CommandReach.page,
  );
  static const surround = ItemCommand(
    id: "surround",
    label: "Put an area around",
    description:
        "Keep the selected items together on a tinted area that moves them "
        "along.",
    keys: EditableKeys([KeyChord(LogicalKeyboardKey.keyW)]),
  );
  static const tidyUp = ItemCommand(
    id: "tidy_up",
    label: "Tidy up",
    description:
        "Put the selected items, or all of the graph, in the order of their "
        "lines.",
    keys: EditableKeys([KeyChord(LogicalKeyboardKey.keyT)]),
    reach: CommandReach.page,
  );
}

/// Commands that move the focus.
abstract final class NavigationCommands {
  static const goLeft = DirectionCommand(
    direction: TraversalDirection.left,
    id: "go_left",
    label: "Left",
    description: "Choose another key that works like the left arrow.",
    keys: EditableKeys(
      [KeyChord(LogicalKeyboardKey.keyH)],
      always: [KeyChord(LogicalKeyboardKey.arrowLeft)],
    ),
  );
  static const goDown = DirectionCommand(
    direction: TraversalDirection.down,
    id: "go_down",
    label: "Down",
    description: "Choose another key that works like the down arrow.",
    keys: EditableKeys(
      [KeyChord(LogicalKeyboardKey.keyJ)],
      always: [KeyChord(LogicalKeyboardKey.arrowDown)],
    ),
  );
  static const goUp = DirectionCommand(
    direction: TraversalDirection.up,
    id: "go_up",
    label: "Up",
    description: "Choose another key that works like the up arrow.",
    keys: EditableKeys(
      [KeyChord(LogicalKeyboardKey.keyK)],
      always: [KeyChord(LogicalKeyboardKey.arrowUp)],
    ),
  );
  static const goRight = DirectionCommand(
    direction: TraversalDirection.right,
    id: "go_right",
    label: "Right",
    description: "Choose another key that works like the right arrow.",
    keys: EditableKeys(
      [KeyChord(LogicalKeyboardKey.keyL)],
      always: [KeyChord(LogicalKeyboardKey.arrowRight)],
    ),
  );
  static const moveFocus = ModeCommand(
    mode: CommandMode.normal,
    id: "move_focus",
    label: "Move between controls",
    description: "Go to the nearest button, field or item in that direction.",
    keys: DirectionKeys(),
  );
  static const switchPane = GlobalCommand(
    id: "switch_pane",
    label: "Switch panels",
    description: "Jump to the part of the screen in that direction.",
    keys: DirectionKeys(control: true),
  );
  static const next = GlobalCommand(
    id: "next",
    label: "Go forward",
    description: "Move to the next button, field, result or suggestion.",
    keys: EditableKeys(
      [KeyChord(LogicalKeyboardKey.keyN, control: true)],
      always: [KeyChord(LogicalKeyboardKey.tab)],
    ),
    intent: CommandFlutterIntent<NextFocusIntent>(NextFocusIntent()),
  );
  static const previous = GlobalCommand(
    id: "previous",
    label: "Go back",
    description: "Move to the previous button, field, result or suggestion.",
    keys: EditableKeys(
      [KeyChord(LogicalKeyboardKey.keyP, control: true)],
      always: [KeyChord(LogicalKeyboardKey.tab, shift: true)],
    ),
    intent: CommandFlutterIntent<PreviousFocusIntent>(PreviousFocusIntent()),
  );
  static const pageUp = GlobalCommand(
    id: "page_up",
    label: "Scroll up",
    description: "Move up by one screen at a time.",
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
    label: "Scroll down",
    description: "Move down by one screen at a time.",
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
  static const openOrganization = ItemCommand(
    place: CommandPlace.organizations,
    id: "open_organization",
    label: "Open by number",
    description: "Go into one of your first nine organizations.",
    keys: NumberKeys(),
    repeats: false,
    reach: CommandReach.page,
  );
  static const dismiss = GlobalCommand(
    id: "dismiss",
    label: "Close or clear",
    description:
        "Close a menu or dialog, put back what you drag, or clear your "
        "selection.",
    keys: FixedKeys([KeyChord(LogicalKeyboardKey.escape)]),
    intent: CommandFlutterIntent<DismissIntent>(DismissIntent()),
  );

  /// Has no Flutter intent on purpose: a page route answers [DismissIntent]
  /// with a disabled action of its own, which would swallow the key.
  static const leaveMode = GlobalCommand(
    id: "leave_mode",
    label: "Finish editing",
    description: "Stop typing, moving or resizing and keep your changes.",
    keys: FixedKeys([KeyChord(LogicalKeyboardKey.escape)]),
    reach: CommandReach.mode,
  );
}

/// Commands for the edge of a side panel.
abstract final class SidePanelCommands {
  static const findField = ItemCommand(
    place: CommandPlace.sidePanel,
    id: "find_field",
    label: "Find a field",
    description: "Go to a field of what you selected by its name or value.",
    keys: EditableKeys([KeyChord(LogicalKeyboardKey.keyF, primary: true)]),
    reach: CommandReach.page,
  );
  static const moveEdgeLeft = ItemCommand(
    place: CommandPlace.sidePanel,
    id: "move_edge_left",
    label: "Move edge left",
    description: "Narrow the sidebar or widen the inspector.",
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
    description: "Widen the sidebar or narrow the inspector.",
    keys: EditableKeys(
      [KeyChord(LogicalKeyboardKey.period)],
      alsoWith: {HeldKey.shift},
    ),
    reach: CommandReach.page,
  );
  static const normalSize = ItemCommand(
    place: CommandPlace.sidePanel,
    id: "normal_size",
    label: "Reset width",
    description: "Restore the original width of the panel you’re using.",
    keys: EditableKeys([KeyChord(LogicalKeyboardKey.slash)]),
    reach: CommandReach.page,
  );
}

/// Commands for the results of a search.
abstract final class SearchCommands {
  static const highlightResult = ItemCommand(
    place: CommandPlace.search,
    id: "highlight_result",
    label: "Browse results",
    description: "Move through results or suggestions without choosing one.",
    keys: DirectionKeys(arrowsOnly: true, axis: Axis.vertical),
  );
  static const useResult = ItemCommand(
    place: CommandPlace.search,
    id: "use_result",
    label: "Choose result",
    description: "Open the highlighted result or fill in the suggestion.",
    keys: FixedKeys([KeyChord(LogicalKeyboardKey.enter)]),
    repeats: false,
  );
  static const selectResult = ItemCommand(
    place: CommandPlace.search,
    id: "select_result",
    label: "Select result",
    description: "Select the highlighted result or press again to deselect it.",
    keys: FixedKeys([KeyChord(LogicalKeyboardKey.space)]),
  );
  static const openResult = ItemCommand(
    place: CommandPlace.search,
    id: "open_result",
    label: "Choose by number",
    description:
        "Pick one of the first nine results without moving through the list.",
    keys: NumberKeys(primary: true),
  );
  static const showActions = ItemCommand(
    place: CommandPlace.search,
    id: "show_actions",
    label: "Show more actions",
    description: "See what else you can do with the highlighted result.",
    keys: FixedKeys([KeyChord(LogicalKeyboardKey.tab)]),
  );
  static const completeFilter = ItemCommand(
    place: CommandPlace.search,
    id: "complete_filter",
    label: "Complete filter",
    description: "Finish the filter name or the value you are typing.",
    keys: FixedKeys([KeyChord(LogicalKeyboardKey.tab)]),
  );
  static const removeFilter = ModeCommand(
    mode: CommandMode.typing,
    id: "remove_filter",
    label: "Remove filter",
    description: "Take out the filter right before the cursor.",
    keys: FixedKeys([KeyChord(LogicalKeyboardKey.backspace)]),
    repeats: false,
  );
  static const showNewOrder = ItemCommand(
    place: CommandPlace.search,
    id: "show_new_order",
    label: "Show new order",
    description: "Reorder the results when something changes while you search.",
    keys: EditableKeys([KeyChord(LogicalKeyboardKey.enter, shift: true)]),
  );
}

/// Commands for fields, lists and everything else that holds a value.
abstract final class FieldCommands {
  static const suggestFormula = ModeCommand(
    mode: CommandMode.typing,
    id: "formula_completion_ask",
    label: "Suggest completions",
    description: "See what you can type next at this point in the formula.",
    keys: EditableKeys([KeyChord(LogicalKeyboardKey.space, control: true)]),
    repeats: false,
  );
  static const explainFormula = ModeCommand(
    mode: CommandMode.typing,
    id: "formula_explain",
    label: "Explain formula",
    description: "Find out what the part under your cursor does.",
    keys: EditableKeys([KeyChord(LogicalKeyboardKey.keyI, control: true)]),
    repeats: false,
  );
  static const fixFormula = ModeCommand(
    mode: CommandMode.typing,
    id: "formula_fix",
    label: "Fix a problem",
    description: "Take the change that is offered for what is wrong.",
    keys: EditableKeys([KeyChord(LogicalKeyboardKey.period, primary: true)]),
    repeats: false,
  );
  static const switchFormula = ItemCommand(
    place: CommandPlace.field,
    id: "formula_switch",
    label: "Switch to a formula or back",
    description:
        "Let a formula work out the value, or fill it in yourself again. What "
        "you had is kept.",
    keys: EditableKeys([KeyChord(LogicalKeyboardKey.keyE, primary: true)]),
    repeats: false,
  );
  static const openFormula = ItemCommand(
    place: CommandPlace.field,
    id: "formula_open",
    label: "Write in a larger editor",
    description: "Open the formula with more room around it.",
    keys: EditableKeys([
      KeyChord(LogicalKeyboardKey.keyE, primary: true, shift: true),
    ]),
    repeats: false,
  );
  static const explainField = ItemCommand(
    place: CommandPlace.field,
    id: "field_explain",
    label: "What is this for",
    description: "Read what the field you are in does.",
    keys: EditableKeys([KeyChord(LogicalKeyboardKey.f1)]),
    repeats: false,
  );
  static const findInFormula = ItemCommand(
    place: CommandPlace.formulaEditor,
    id: "formula_find",
    label: "Find in the formula",
    description: "Look for a word in the large editor.",
    keys: EditableKeys([KeyChord(LogicalKeyboardKey.keyF, primary: true)]),
    repeats: false,
  );
  static const commentFormula = ModeCommand(
    mode: CommandMode.typing,
    id: "formula_comment",
    label: "Turn lines into notes",
    description:
        "Leave the selected lines out of the formula, or put them back.",
    keys: EditableKeys([KeyChord(LogicalKeyboardKey.slash, primary: true)]),
    repeats: false,
  );
  static const widenSelection = ModeCommand(
    mode: CommandMode.typing,
    id: "formula_widen",
    label: "Select more around it",
    description: "Go from a word to its call, and on to the whole formula.",
    keys: EditableKeys([
      KeyChord(LogicalKeyboardKey.space, control: true, shift: true),
    ]),
  );
  static const eraseBefore = ModeCommand(
    mode: CommandMode.typing,
    id: "erase_before",
    label: "Remove an entry",
    description: "Remove the last digit you typed.",
    keys: FixedKeys([
      KeyChord(LogicalKeyboardKey.backspace),
      KeyChord(LogicalKeyboardKey.delete),
    ]),
  );
  static const togglePicker = ItemCommand(
    place: CommandPlace.picker,
    id: "toggle_picker",
    label: "Open or close picker",
    description: "Show the color palette or calendar beside the field.",
    keys: EditableKeys([KeyChord(LogicalKeyboardKey.keyP)]),
  );
  static const favoriteColor = ItemCommand(
    place: CommandPlace.picker,
    id: "favorite_color",
    label: "Save favorite color",
    description:
        "Add this color to your favorites or press again to remove it.",
    keys: EditableKeys([KeyChord(LogicalKeyboardKey.keyF)]),
  );
  static const chooseColorFormat = ItemCommand(
    place: CommandPlace.picker,
    id: "choose_color_format",
    label: "Change color format",
    description: "Show the same color as HEX, RGB or HSL, in that order.",
    keys: NumberKeys(primary: true, count: 3),
  );
  static const moveEarlier = ItemCommand(
    place: CommandPlace.list,
    id: "move_earlier",
    label: "Move earlier",
    description: "Swap this item with the one before it.",
    keys: EditableKeys([KeyChord(LogicalKeyboardKey.arrowUp, alt: true)]),
  );
  static const moveLater = ItemCommand(
    place: CommandPlace.list,
    id: "move_later",
    label: "Move later",
    description: "Swap this item with the one after it.",
    keys: EditableKeys([KeyChord(LogicalKeyboardKey.arrowDown, alt: true)]),
  );
  static const discardEdit = GlobalCommand(
    id: "discard_edit",
    label: "Cancel entry",
    description: "Leave a search or picker without choosing another value.",
    keys: EditableKeys([KeyChord(LogicalKeyboardKey.escape, primary: true)]),
    intent: CommandFlutterIntent<CancelIntent>(CancelIntent()),
  );
  static const changeValue = ItemCommand(
    id: "change_value",
    label: "Adjust value",
    description:
        "Move a slider, change a choice or pick a nearby date or color.",
    keys: DirectionKeys(optionalShift: true),
  );
  static const changeFinely = ItemCommand(
    id: "change_finely",
    label: "Fine-tune color",
    description: "Adjust saturation or brightness in smaller steps.",
    keys: DirectionKeys(control: true),
  );
  static const walkChoices = ItemCommand(
    id: "walk_choices",
    label: "Browse choices",
    description: "Move through a menu.",
    keys: DirectionKeys(arrowsOnly: true, optionalShift: true),
  );
  static const stepNumber = ItemCommand(
    place: CommandPlace.field,
    id: "step_number",
    label: "Adjust number",
    description: "Use up or down to change the number at the cursor.",
    keys: DirectionKeys(
      arrowsOnly: true,
      optionalShift: true,
      axis: Axis.vertical,
    ),
  );
  static const bigStepUp = ItemCommand(
    place: CommandPlace.field,
    id: "big_step_up",
    label: "Jump up",
    description: "Increase the value by a larger step or go back a month.",
    keys: FixedKeys([KeyChord(LogicalKeyboardKey.pageUp, optionalShift: true)]),
  );
  static const bigStepDown = ItemCommand(
    place: CommandPlace.field,
    id: "big_step_down",
    label: "Jump down",
    description: "Decrease the value by a larger step or go forward a month.",
    keys: FixedKeys([
      KeyChord(LogicalKeyboardKey.pageDown, optionalShift: true),
    ]),
  );
  static const first = ItemCommand(
    place: CommandPlace.field,
    id: "first",
    label: "Go to first",
    description: "Jump to the first choice or the lowest value.",
    keys: FixedKeys([KeyChord(LogicalKeyboardKey.home)]),
  );
  static const last = ItemCommand(
    place: CommandPlace.field,
    id: "last",
    label: "Go to last",
    description: "Jump to the last choice or the highest value.",
    keys: FixedKeys([KeyChord(LogicalKeyboardKey.end)]),
  );
}

/// Keys that change what another key or a click does.
abstract final class HeldCommands {
  static const biggerSteps = HeldCommand(
    key: HeldKey.shift,
    id: "bigger_steps",
    label: "Take bigger steps",
    description: "Hold while adjusting a value, a timeline or a panel edge.",
  );
  static const selectRange = HeldCommand(
    key: HeldKey.shift,
    id: "select_range",
    label: "Select a range with a click",
    description:
        "Hold this key and click to select everything up to that item.",
  );
  static const selectOne = HeldCommand(
    key: HeldKey.primary,
    id: "select_one",
    label: "Add or remove one with a click",
    description: "Hold this key and click to keep the rest of your selection.",
  );
  static const addWithBox = HeldCommand(
    key: HeldKey.shift,
    id: "add_with_box",
    label: "Add with a box",
    description:
        "Drag over the empty ground of a canvas or a timeline to select what "
        "the box touches. Hold this key to keep the rest of your selection.",
  );
  static const moveView = HeldCommand(
    key: HeldKey.space,
    id: "move_view",
    label: "Move the view",
    description:
        "Hold this key and drag to move a canvas or a timeline. Dragging with "
        "the right mouse button does the same.",
  );
  static const bothEdges = HeldCommand(
    key: HeldKey.alt,
    id: "both_edges",
    label: "Move both edges",
    description:
        "Hold this key and drag the edge of a timeline segment to move the one "
        "it touches too.",
  );
  static const withoutSnapping = HeldCommand(
    key: HeldKey.primary,
    id: "without_snapping",
    label: "Move freely",
    description:
        "Hold this key while dragging on a timeline to stop at any frame.",
  );
  static const zoomWithWheel = HeldCommand(
    key: HeldKey.primary,
    id: "zoom_with_wheel",
    label: "Zoom with scrolling",
    description: "Hold this key and scroll to zoom where the pointer is.",
  );
  static const sizeWithWheel = HeldCommand(
    key: HeldKey.alt,
    id: "size_with_wheel",
    label: "Size tracks with scrolling",
    description:
        "Hold this key and scroll to make all tracks of a timeline taller or "
        "lower.",
  );
}

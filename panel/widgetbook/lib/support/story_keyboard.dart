import "package:typewriter_panel/typewriter_panel.dart";
import "package:widgetbook_workspace/support/press.dart";

/// Protects typing in a field of the catalog in [child], such as a text knob,
/// from the stories it shows.
///
/// Every letter in a knob starts the panel of the story again, and a panel that
/// starts asks for the keyboard: its navigator does, and so does a window it
/// opens. While someone types outside of a story, no [StoryKeyboard] below
/// takes the keyboard, and the [Press]es of a story do not end the typing.
class CatalogKeyboard extends StatefulWidget {
  const CatalogKeyboard({required this.child, super.key});

  final Widget child;

  @override
  State<CatalogKeyboard> createState() => _CatalogKeyboardState();
}

class _CatalogKeyboardState extends State<CatalogKeyboard> {
  final _typesOutsideStory = ValueNotifier(false);

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_focusChanged);
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_focusChanged);
    _typesOutsideStory.dispose();
    super.dispose();
  }

  void _focusChanged() {
    final focused = FocusManager.instance.primaryFocus?.context;
    _typesOutsideStory.value =
        focused?.findAncestorStateOfType<EditableTextState>() != null &&
        !PressedAtStart.holds(focused!);
  }

  @override
  Widget build(BuildContext context) => _CatalogTyping(
    typesOutsideStory: _typesOutsideStory,
    child: Actions(
      actions: {EditableTextTapOutsideIntent: _LeaveFieldAction()},
      child: widget.child,
    ),
  );
}

class _CatalogTyping extends InheritedWidget {
  const _CatalogTyping({required this.typesOutsideStory, required super.child});

  final ValueListenable<bool> typesOutsideStory;

  @override
  bool updateShouldNotify(_CatalogTyping oldWidget) =>
      typesOutsideStory != oldWidget.typesOutsideStory;
}

/// A click outside of a field takes the keyboard from it, except when a story
/// made that click and the field is not in a story.
class _LeaveFieldAction extends Action<EditableTextTapOutsideIntent> {
  @override
  void invoke(EditableTextTapOutsideIntent intent) {
    final field = intent.focusNode.context;
    if (PressedAtStart.made(intent.pointerDownEvent) &&
        field != null &&
        !PressedAtStart.holds(field)) {
      return;
    }
    callingAction?.invoke(intent);
  }
}

/// Lets the story in [child] have the keyboard, except while someone types
/// elsewhere in the [CatalogKeyboard].
class StoryKeyboard extends HookWidget {
  const StoryKeyboard({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final typesOutside = context
        .dependOnInheritedWidgetOfExactType<_CatalogTyping>()
        ?.typesOutsideStory;
    final scope = useFocusScopeNode(
      debugLabel: "Story",
      canRequestFocus: !(typesOutside?.value ?? false),
    );
    useEffect(() {
      if (typesOutside == null) return null;
      void update() => scope.canRequestFocus = !typesOutside.value;
      typesOutside.addListener(update);
      return () => typesOutside.removeListener(update);
    }, [typesOutside, scope]);
    return FocusScope.withExternalFocusNode(
      focusScopeNode: scope,
      child: child,
    );
  }
}

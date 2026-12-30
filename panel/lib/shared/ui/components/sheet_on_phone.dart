import "package:typewriter_panel/typewriter_panel.dart";

/// Opens [content] in a sheet where the window is too narrow for a popup.
///
/// Both follow the same [controller], so whatever opens the one opens the
/// other. [popup] is what a wide window shows, an [AnchoredPopup] with that
/// controller, and [trigger] is what a phone shows in its place.
class SheetOnPhone extends HookWidget {
  const SheetOnPhone({
    required this.controller,
    required this.content,
    required this.trigger,
    required this.popup,
    super.key,
  });

  final AnchoredPopupController controller;
  final Widget Function(BuildContext context, VoidCallback close) content;
  final Widget trigger;
  final Widget popup;

  @override
  Widget build(BuildContext context) {
    final phone = context.isMobile;
    final latest = useRef(content)..value = content;
    useEffect(() {
      if (!phone) return null;
      BuildContext? sheet;
      var open = false;
      void changed() {
        final focused = controller.presentation == PopupPresentation.focused;
        if (open && !focused) {
          if (sheet case final sheet? when sheet.mounted) Navigator.pop(sheet);
          return;
        }
        if (open || !focused) return;
        open = true;
        unawaited(
          showPanelSheet<void>(
            context: context,
            builder: (context) {
              sheet = context;
              return latest.value(context, () => Navigator.pop(context));
            },
          ).whenComplete(() {
            open = false;
            sheet = null;
            if (context.mounted) controller.close();
          }),
        );
      }

      controller.addListener(changed);
      return () => controller.removeListener(changed);
    }, [phone, controller]);
    return phone ? trigger : popup;
  }
}

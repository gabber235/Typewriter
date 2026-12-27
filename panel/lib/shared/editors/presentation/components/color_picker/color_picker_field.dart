import "package:typewriter_panel/typewriter_panel.dart";

/// Edits one color value in the shared editor surface.
///
/// The bound editor owns the color and receives every valid change through
/// [onChanged]. Closing the picker keeps the current value. A [mixed] field
/// keeps differing bound values distinct until a person chooses a replacement
/// color. Supply [onCleared] to allow empty text to remove the value.
class ColorPickerField extends HookConsumerWidget {
  const ColorPickerField({
    required this.color,
    required this.includeAlpha,
    required this.onChanged,
    this.mixed = false,
    this.onCleared,
    this.onDone,
    this.editingFormat = ColorFieldFormat.hex,
    this.display,
    this.selectsAll = false,
    this.showSwatch = true,
    this.showDefaultIcon = true,
    this.parts = const ColorPickerParts(),
    this.popup = const PickerPopup(),
    this.look = const FieldLook(),
    this.statesController,
    this.enabled = true,
    this.readOnly = false,
    this.semanticLabel,
    this.semanticHint,
    super.key,
  }) : assert(!mixed || color == null);

  final Color? color;

  /// Whether selected owners disagree, independently of an empty color.
  final bool mixed;
  final bool includeAlpha;
  final ValueChanged<Color> onChanged;
  final VoidCallback? onCleared;

  /// Receives the text of the value once a person is done with it, by typing or
  /// in the picker.
  final ValueChanged<TextEditingValue>? onDone;
  final ColorFieldFormat editingFormat;
  final String Function(Color)? display;
  final bool selectsAll;
  final bool showSwatch;
  final bool showDefaultIcon;
  final ColorPickerParts parts;
  final PickerPopup popup;
  final FieldLook look;
  final WidgetStatesController? statesController;
  final bool enabled;
  final bool readOnly;

  /// The name assistive technology reads for the color text input.
  final String? semanticLabel;

  /// What assistive technology reads after [semanticLabel].
  final String? semanticHint;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final candidate = useRef(color);
    final openingColor = useRef(color?.argbValue);
    final library = ref.watch(colorLibraryProvider);
    final currentColor = color;
    final pickerColor = currentColor ?? Theme.of(context).colorScheme.primary;
    String write(Color value) => value.toEditorColorText(
      format: editingFormat,
      includeAlpha: includeAlpha,
    );

    void remember() {
      openingColor.value = currentColor?.argbValue;
      candidate.value = currentColor;
    }

    void finish() {
      if (candidate.value case final chosen?) {
        onDone?.call(TextEditingValue(text: write(chosen)));
      }
      if (currentColor != null &&
          openingColor.value != currentColor.argbValue) {
        ref
            .read(colorLibraryProvider.notifier)
            .recordRecent(currentColor.argbValue);
      }
    }

    final editable = enabled && !readOnly;

    Future<void> copyColor() {
      if (currentColor == null) return Future.value();
      return Clipboard.setData(
        ClipboardData(text: currentColor.formatHex(includeAlpha: includeAlpha)),
      );
    }

    void toggleFavorite() {
      if (currentColor == null) return;
      ref
          .read(colorLibraryProvider.notifier)
          .toggleFavorite(currentColor.argbValue);
    }

    final isFavorite =
        currentColor != null &&
        library.favorites.contains(currentColor.argbValue);
    Widget? swatchOf(PickerControl picker) =>
        !showSwatch || (!showDefaultIcon && currentColor == null && !mixed)
        ? null
        : MouseRegion(
            cursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
            child: GestureDetector(
              onTap: enabled ? picker.toggle : null,
              child: mixed
                  ? const MixedColorSwatch()
                  : currentColor == null
                  ? const Icon(Icons.palette_outlined, size: 20)
                  : ColorPreview(
                      color: currentColor,
                      size: 20,
                      borderRadius: context.shapes.smallBorderRadius,
                    ),
            ),
          );
    return PickerAnchor(
      size: const Size(340, 620),
      popup: popup,
      onOpen: remember,
      onClose: finish,
      picker: (context, picker) => ColorPickerSurface(
        color: pickerColor,
        includeAlpha: includeAlpha,
        parts: parts,
        popup: popup,
        enabled: editable,
        replacing: mixed,
        onChanged: (next) {
          candidate.value = next;
          onChanged(next);
        },
        onClose: picker.close,
      ),
      field: (context, picker) {
        final leading = [?look.leading, ?swatchOf(picker)];
        return ValidatedTextField<Color>(
          value: currentColor,
          mixed: mixed,
          readOnly: !editable,
          enabled: enabled,
          semanticLabel: semanticLabel,
          semanticHint: semanticHint,
          statesController: statesController,
          display: display,
          format: FieldFormat.by(
            name: includeAlpha ? "ARGB color" : "RGB color",
            write: write,
            read: (text) => parseEditorColorText(
              text,
              format: editingFormat,
              includeAlpha: includeAlpha,
            ),
            entry: TextEntry(selectsAll: selectsAll),
          ),
          onChanged: onChanged,
          onCleared: onCleared,
          events: FieldEvents(onCommitted: onDone),
          onDone: (value) {
            if (value.argbValue != currentColor?.argbValue) {
              ref
                  .read(colorLibraryProvider.notifier)
                  .recordRecent(value.argbValue);
            }
          },
          keys: FieldKeys(
            standing: [
              if (enabled && parts.copy && currentColor != null)
                ActionShortcut(
                  command: ItemCommands.copy,
                  label: "Copy Color",
                  priority: 1000,
                  onInvoke: (_) => copyColor(),
                ),
              if (editable && currentColor != null)
                ActionShortcut(
                  command: FieldCommands.favoriteColor,
                  label: isFavorite ? "Remove Favorite" : "Add Favorite",
                  description: isFavorite
                      ? "Remove the current color from favorites"
                      : "Add the current color to favorites",
                  priority: 1001,
                  onInvoke: (_) => toggleFavorite(),
                ),
              if (enabled)
                ActionShortcut(
                  command: FieldCommands.togglePicker,
                  label: picker.isOpen ? "Close Picker" : "Open Picker",
                  description: picker.isOpen
                      ? "Close the color picker"
                      : "Open the color picker",
                  priority: 1002,
                  onInvoke: (_) => picker.toggle(),
                ),
            ],
          ),
          look: look.copyWith(
            hint: mixed ? "Multiple colors" : look.hint,
            help: !mixed && currentColor == null
                ? "This value is Unfilled"
                : null,
            leading: leading.isEmpty
                ? null
                : leading.length == 1
                ? leading.single
                : Row(mainAxisSize: MainAxisSize.min, children: leading),
            trailing: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ...look.trailing,
                  if (parts.copy)
                    Button.icon(
                      label: "Copy color",
                      command: ItemCommands.copy,
                      size: ButtonSize.small,
                      icon: const Icones(MaterialSymbols.content_copy_rounded),
                      onPressed: enabled ? copyColor : null,
                    ),
                  Button.icon(
                    focusNode: picker.button,
                    label: picker.isOpen
                        ? "Close color picker"
                        : "Open color picker",
                    command: FieldCommands.togglePicker,
                    size: ButtonSize.small,
                    onPressed: enabled ? picker.toggle : null,
                    icon: const Icones(MaterialSymbols.palette, size: 18),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

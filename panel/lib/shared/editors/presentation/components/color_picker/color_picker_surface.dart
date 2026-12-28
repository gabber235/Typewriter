import "package:typewriter_panel/typewriter_panel.dart";

/// Presents the color editing controls used by [ColorPickerField].
///
/// [color] remains owned by the field and its editor binding. Every valid
/// control change is emitted through [onChanged]. This surface remembers the
/// format choice and the last meaningful hue for grayscale adjustments. When alpha
/// is excluded, updates are normalized to opaque values before emission.
/// [replacing] identifies a mixed selection where the first chosen color is a
/// replacement rather than an edit to one shared value.
class ColorPickerSurface extends HookConsumerWidget {
  const ColorPickerSurface({
    required this.color,
    required this.includeAlpha,
    required this.onChanged,
    required this.onClose,
    this.enabled = true,
    this.replacing = false,
    this.parts = const ColorPickerParts(),
    this.popup = const PickerPopup(),
    super.key,
  });

  final Color color;
  final bool includeAlpha;
  final ValueChanged<Color> onChanged;
  final VoidCallback onClose;
  final bool enabled;
  final bool replacing;
  final ColorPickerParts parts;
  final PickerPopup popup;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(colorLibraryProvider);
    final libraryController = ref.read(colorLibraryProvider.notifier);
    final localFormat = useState(parts.format);
    void setFormat(ColorFieldFormat value) {
      if (parts.format == null) {
        libraryController.setFormat(value);
      } else {
        localFormat.value = value;
      }
    }

    final incomingHsv = HSVColor.fromColor(color);
    final rememberedHue = useState(incomingHsv.hue);
    final hsv = hsvWithPreservedHue(color, rememberedHue.value);

    void update(Color next) {
      final value = includeAlpha
          ? next
          : Color(0xFF000000 | next.toARGB32() & 0xFFFFFF);
      final nextHsv = HSVColor.fromColor(value);
      if (nextHsv.saturation > 0.0001) rememberedHue.value = nextHsv.hue;
      onChanged(value);
    }

    final isFavorite = library.favorites.contains(color.argbValue);
    void toggleFavorite() => libraryController.toggleFavorite(color.argbValue);
    Future<void> copy() => Clipboard.setData(
      ClipboardData(text: color.formatHex(includeAlpha: includeAlpha)),
    );
    // While a person types a color, the letters belong to the text.
    final typing = ref.watch(activeCommandModeProvider) == CommandMode.typing;

    return FocusScope(
      child: FocusTraversalGroup(
        policy: OrderedTraversalPolicy(
          requestFocusCallback: FollowsFocus.onlyFocus,
        ),
        child: RegisteredActionShortcuts(
          shortcuts: [
            if (parts.formats)
              ActionShortcut.number(
                command: FieldCommands.chooseColorFormat,
                priority: 0,
                count: ColorFieldFormat.values.length,
                onNumber: (_, index) =>
                    setFormat(ColorFieldFormat.values[index]),
              ),
            if (!typing) ...[
              if (parts.copy)
                ActionShortcut(
                  command: ItemCommands.copy,
                  label: "Copy color",
                  priority: 0,
                  onInvoke: (_) => copy(),
                ),
              if (enabled)
                ActionShortcut(
                  command: FieldCommands.favoriteColor,
                  priority: 0,
                  onInvoke: (_) => toggleFavorite(),
                ),
              ActionShortcut(
                command: FieldCommands.togglePicker,
                priority: 0,
                onInvoke: (_) => onClose(),
              ),
            ],
          ],
          child: MenuSurface(
            color: popup.color,
            shape: popup.shape,
            child: Material(
              type: MaterialType.transparency,
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: 340,
                  maxHeight: 620,
                ),
                child: SingleChildScrollView(
                  padding: popup.padding ?? const EdgeInsets.all(14),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: context.spacing.space3,
                    children: [
                      if (replacing)
                        const Text("Choose one replacement color."),
                      SizedBox(
                        height: 180,
                        child: ColorArea(
                          color: hsv,
                          enabled: enabled,
                          autofocus: true,
                          onChanged: (value) => update(value.toColor()),
                        ),
                      ),
                      ColorChannelSlider(
                        label: "Hue",
                        value: hsv.hue / 360,
                        divisions: 360,
                        enabled: enabled,
                        gradient: const LinearGradient(
                          colors: [
                            Color(0xFFFF0000),
                            Color(0xFFFFFF00),
                            Color(0xFF00FF00),
                            Color(0xFF00FFFF),
                            Color(0xFF0000FF),
                            Color(0xFFFF00FF),
                            Color(0xFFFF0000),
                          ],
                        ),
                        onChanged: (value) {
                          rememberedHue.value = value * 360;
                          update(hsv.withHue(value * 360).toColor());
                        },
                      ),
                      if (includeAlpha)
                        ColorChannelSlider(
                          label: "Opacity",
                          value: color.alphaByte / 255,
                          divisions: 100,
                          checkerboard: true,
                          enabled: enabled,
                          gradient: LinearGradient(
                            colors: [
                              color.withValues(alpha: 0),
                              color.withValues(alpha: 1),
                            ],
                          ),
                          onChanged: (value) =>
                              update(color.withValues(alpha: value)),
                        ),
                      Row(
                        children: [
                          ColorPreview(
                            key: const ValueKey("color_picker_preview"),
                            color: color,
                            size: 48,
                            borderRadius: context.shapes.mediumBorderRadius,
                          ),
                          const Spacer(),
                          if (parts.copy)
                            Button.icon(
                              label: "Copy color",
                              command: ItemCommands.copy,
                              icon: const Icones(
                                MaterialSymbols.content_copy_rounded,
                              ),
                              onPressed: copy,
                            ),
                          Button.icon(
                            label: isFavorite
                                ? "Remove from favorites"
                                : "Add to favorites",
                            command: FieldCommands.favoriteColor,
                            icon: Icones(
                              isFavorite
                                  ? MaterialSymbols.star_rounded
                                  : MaterialSymbols.star_outline_rounded,
                            ),
                            onPressed: enabled ? toggleFavorite : null,
                          ),
                        ],
                      ),
                      if (!includeAlpha && color.alphaByte != 0xFF)
                        const Admonition.warning(
                          child: Text(
                            "This opaque editor will set alpha to FF when the color changes.",
                          ),
                        ),
                      ColorFields(
                        color: color,
                        format: localFormat.value ?? library.format,
                        showFormatSelector: parts.formats,
                        includeAlpha: includeAlpha,
                        enabled: enabled,
                        onFormatChanged: setFormat,
                        onChanged: update,
                      ),
                      if (parts.swatches.isNotEmpty)
                        ColorSwatchGrid(
                          label: "Offered colors",
                          colors: parts.swatches,
                          enabled: enabled,
                          onSelected: (value) => update(Color(value)),
                        ),
                      if (library.recent.isNotEmpty) ...[
                        Text(
                          "Recent",
                          style: Theme.of(context).textTheme.labelMedium,
                        ),
                        ColorSwatchGrid(
                          label: "Recent colors",
                          colors: library.recent,
                          enabled: enabled,
                          onSelected: (value) => update(Color(value)),
                        ),
                      ],
                      if (library.favorites.isNotEmpty) ...[
                        Text(
                          "Favorites",
                          style: Theme.of(context).textTheme.labelMedium,
                        ),
                        ColorSwatchGrid(
                          label: "Favorite colors",
                          colors: library.favorites,
                          enabled: enabled,
                          onSelected: (value) => update(Color(value)),
                          onRemoved: libraryController.removeFavorite,
                          onReordered: libraryController.replaceFavorites,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// What a color picker offers besides choosing a color.
@immutable
final class ColorPickerParts {
  const ColorPickerParts({
    this.format,
    this.formats = true,
    this.copy = true,
    this.swatches = const [],
  });

  /// The format it starts with, or null for the one a person used last.
  final ColorFieldFormat? format;

  /// Whether a person can choose another format.
  final bool formats;
  final bool copy;

  /// Colors to choose from at once.
  final List<int> swatches;
}

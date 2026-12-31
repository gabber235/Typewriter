import "package:typewriter_panel/typewriter_panel.dart";

part "shortcut_display.freezed.dart";

// Base spacing between displayed keys before applying visual density.
const double _kLabelItemDefaultSpacing = 8;

// Compact density must retain this much separation between keys.
const double _kLabelItemMinSpacing = 4;

/// Selects the visual treatment used for keyboard shortcut keys.
@freezed
sealed class KeyStyle with _$KeyStyle {
  /// Uses a filled key with an optional shadow.
  const factory KeyStyle.solid({
    Color? backgroundColor,
    Color? foregroundColor,
    Color? shadowColor,
  }) = SolidKeyStyle;

  /// Uses a transparent key with an optional border.
  const factory KeyStyle.outline({Color? foregroundColor, Color? borderColor}) =
      OutlineKeyStyle;
}

/// Renders one logical keyboard key using a platform familiar symbol when available.
///
/// Unknown character producing keys use their uppercase character. Other keys
/// fall back to [LogicalKeyboardKey.keyLabel].
class LogicalKeyBoardDisplay extends StatelessWidget {
  const LogicalKeyBoardDisplay({
    required this.keyBoardKey,
    this.style = const KeyStyle.solid(),
    this.size = 12,
    super.key,
  });

  final LogicalKeyboardKey keyBoardKey;
  final double size;
  final KeyStyle style;

  @override
  Widget build(BuildContext context) {
    return _KeyDisplay(size: size, style: style, child: _buildKey(context));
  }

  Widget _buildKey(BuildContext context) {
    switch (keyBoardKey) {
      case LogicalKeyboardKey.control:
      case LogicalKeyboardKey.controlLeft:
      case LogicalKeyboardKey.controlRight:
        return const Icon(CupertinoIcons.control);
      case LogicalKeyboardKey.alt:
      case LogicalKeyboardKey.altLeft:
      case LogicalKeyboardKey.altRight:
        return const Icon(CupertinoIcons.alt);
      case LogicalKeyboardKey.meta:
      case LogicalKeyboardKey.metaLeft:
      case LogicalKeyboardKey.metaRight:
        return const Icon(CupertinoIcons.command);
      case LogicalKeyboardKey.shift:
      case LogicalKeyboardKey.shiftLeft:
      case LogicalKeyboardKey.shiftRight:
        return const Icon(CupertinoIcons.shift_fill);

      case LogicalKeyboardKey.backspace:
        return const Icon(Icons.backspace_rounded);
      case LogicalKeyboardKey.delete:
        return Text("Del");
      case LogicalKeyboardKey.enter:
        return const Icon(Icons.keyboard_return_rounded);
      case LogicalKeyboardKey.numpadEnter:
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text("Num"),
            SizedBox(width: context.spacing.space1),
            const Icon(Icons.keyboard_return_rounded),
          ],
        );
      case LogicalKeyboardKey.tab:
        return const Icon(Icons.keyboard_tab_rounded);
      case LogicalKeyboardKey.space:
        return const Icon(Icons.space_bar_rounded);
      case LogicalKeyboardKey.escape:
        return Text("Esc");
      case LogicalKeyboardKey.arrowUp:
        return const Icon(Icons.arrow_upward_rounded);
      case LogicalKeyboardKey.arrowDown:
        return const Icon(Icons.arrow_downward_rounded);
      case LogicalKeyboardKey.arrowLeft:
        return const Icon(Icons.arrow_back_rounded);
      case LogicalKeyboardKey.arrowRight:
        return const Icon(Icons.arrow_forward_rounded);
    }

    // If the trigger is a Unicode character producing key, then use the character
    if (keyBoardKey.isCharacter) {
      return Text(String.fromCharCode(keyBoardKey.keyId).toUpperCase());
    }
    // Fallback to key label if no specific case is matched
    return Text(keyBoardKey.keyLabel);
  }
}

/// Cycles through [shortcuts], showing one shortcut at a time.
///
/// An empty list renders nothing. A single shortcut renders without a timer;
/// multiple shortcuts advance after each [interval] and animate the replacement.
class RotatingShortcuts extends StatelessWidget {
  const RotatingShortcuts({
    required this.shortcuts,
    this.size = 12.0,
    this.style = const KeyStyle.solid(),
    this.interval = const Duration(seconds: 5),
    super.key,
  });

  /// Shortcuts to present in order. An empty list renders nothing.
  final List<ShortcutActivator> shortcuts;

  final double size;
  final KeyStyle style;

  /// Delay between displayed shortcuts when there is more than one.
  final Duration interval;

  @override
  Widget build(BuildContext context) {
    if (shortcuts.isEmpty) {
      return const SizedBox.shrink();
    }
    if (shortcuts.length == 1) {
      return ShortcutDisplay(
        shortcut: shortcuts.first,
        size: size,
        style: style,
      );
    }

    return _Rotation(
      shortcuts: shortcuts,
      size: size,
      style: style,
      interval: interval,
    );
  }
}

/// Its own widget, since the user can change how many keys there are.
class _Rotation extends HookWidget {
  const _Rotation({
    required this.shortcuts,
    required this.size,
    required this.style,
    required this.interval,
  });

  final List<ShortcutActivator> shortcuts;
  final double size;
  final KeyStyle style;
  final Duration interval;

  @override
  Widget build(BuildContext context) {
    final index = useState(0);
    useTimer(interval, (_) {
      index.value = (index.value + 1) % shortcuts.length;
    });

    return ElasticSwitcher(
      child: KeyedSubtree(
        key: ValueKey<int>(index.value),
        child: ShortcutDisplay(
          shortcut: shortcuts[index.value % shortcuts.length],
          size: size,
          style: style,
        ),
      ),
    );
  }
}

/// Displays every key in one [ShortcutActivator] as a compact key sequence.
///
/// Character activators append their character after the logical keys. The
/// widget is informational and does not register or handle the shortcut.
class ShortcutDisplay extends StatelessWidget {
  const ShortcutDisplay({
    required this.shortcut,
    this.size = 12,
    this.style = const KeyStyle.solid(),
    super.key,
  });

  /// Shortcut whose keys and character, if any, are shown.
  final ShortcutActivator shortcut;

  final KeyStyle style;
  final double size;

  /// How far the lower edge of a solid key reaches below it. What frames a key
  /// leaves this much more room there.
  static double edgeOf(BuildContext context) => context.isDarkMode ? 3 : 2;

  @override
  Widget build(BuildContext context) {
    final density = Theme.of(context).visualDensity;
    final double horizontalPadding = max(
      _kLabelItemMinSpacing,
      _kLabelItemDefaultSpacing + density.horizontal * 2,
    );

    return Row(
      spacing: horizontalPadding,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final key in shortcut.keys)
          LogicalKeyBoardDisplay(keyBoardKey: key, size: size, style: style),
        if (shortcut case CharacterActivator(:final character))
          _KeyDisplay(size: size, style: style, child: Text(character)),
      ],
    );
  }
}

class _KeyDisplay extends StatelessWidget {
  const _KeyDisplay({required this.child, required this.style, this.size = 12});
  final Widget child;
  final double size;
  final KeyStyle style;

  @override
  Widget build(BuildContext context) {
    final fixedWidth = switch (child) {
      Text(:final data) => (data?.length ?? 0) <= 1,
      _ => false,
    };
    final resolvedStyle = _resolveStyle(context);

    // The label grows with the text a person enlarges, so the key and a symbol
    // on it grow by the same amount.
    final contentSize = MediaQuery.textScalerOf(context).scale(size);
    final height = contentSize + 8;
    final width = fixedWidth ? contentSize + 8 : null;

    final padding = EdgeInsets.symmetric(horizontal: context.spacing.space1);
    final rounding = context.shapes.smallBorderRadius;

    final text = DefaultTextStyle(
      style: Theme.of(context).textTheme.labelMedium!.copyWith(
        color: resolvedStyle.foregroundColor,
        fontSize: size,
        height: 1,
      ),
      child: IconTheme(
        data: IconThemeData(
          color: resolvedStyle.foregroundColor,
          size: contentSize,
        ),
        child: Center(child: child),
      ),
    );

    switch (style) {
      case SolidKeyStyle():
        return AnimatedContainer(
          duration: 200.ms,
          padding: padding,
          decoration: BoxDecoration(
            borderRadius: rounding,
            color: resolvedStyle.backgroundColor,
            boxShadow: [
              BoxShadow(
                color: resolvedStyle.shadowColor!,
                blurRadius: 0,
                offset: Offset(0, ShortcutDisplay.edgeOf(context)),
              ),
            ],
          ),
          height: height,
          width: width,
          child: Surface(color: resolvedStyle.backgroundColor!, child: text),
        );
      case OutlineKeyStyle():
        return AnimatedContainer(
          duration: 200.ms,
          padding: padding,
          decoration: BoxDecoration(
            borderRadius: rounding,
            border: Border.all(color: resolvedStyle.borderColor!),
          ),
          height: height,
          width: width,
          child: text,
        );
    }
  }

  _ResolvedKeyStyle _resolveStyle(BuildContext context) {
    final style = this.style;
    return switch (style) {
      SolidKeyStyle() => _resolveSolidStyle(context, style),
      OutlineKeyStyle() => _resolveOutlineStyle(context, style),
    };
  }

  _ResolvedKeyStyle _resolveSolidStyle(
    BuildContext context,
    SolidKeyStyle style,
  ) {
    final backgroundColor =
        style.backgroundColor ??
        Theme.of(context).colorScheme.surfaceContainerHighest;
    return _ResolvedKeyStyle(
      backgroundColor: backgroundColor,
      foregroundColor:
          style.foregroundColor ??
          _foregroundColorFor(context, backgroundColor),
      shadowColor:
          style.shadowColor ??
          backgroundColor.darker(context.isDarkMode ? 0.4 : 0.1),
    );
  }

  _ResolvedKeyStyle _resolveOutlineStyle(
    BuildContext context,
    OutlineKeyStyle style,
  ) {
    final foregroundColor =
        style.foregroundColor ??
        _foregroundColorFor(context, Surface.colorOf(context));
    return _ResolvedKeyStyle(
      foregroundColor: foregroundColor,
      borderColor: style.borderColor ?? foregroundColor.withValues(alpha: 0.3),
    );
  }

  /// The theme's text or surface color, whichever contrasts more with
  /// [backgroundColor]; black or white when neither reaches the WCAG AA
  /// ratio for text, so a key label stays readable on any key color.
  Color _foregroundColorFor(BuildContext context, Color backgroundColor) {
    final colors = Theme.of(context).colorScheme;
    final background = backgroundColor.computeLuminance();
    double contrast(Color color) {
      final luminance = color.computeLuminance();
      return (max(luminance, background) + 0.05) /
          (min(luminance, background) + 0.05);
    }

    Color better(Color a, Color b) => contrast(a) >= contrast(b) ? a : b;

    final themed = better(colors.onSurface, colors.surface);
    if (contrast(themed) >= 4.5) return themed;
    return backgroundColor.onBrightness(colors.brightness);
  }
}

class _ResolvedKeyStyle {
  const _ResolvedKeyStyle({
    required this.foregroundColor,
    this.backgroundColor,
    this.borderColor,
    this.shadowColor,
  });

  final Color foregroundColor;
  final Color? backgroundColor;
  final Color? borderColor;
  final Color? shadowColor;
}

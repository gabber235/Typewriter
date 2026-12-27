import "package:typewriter_panel/typewriter_panel.dart";

/// Switches between hexadecimal, RGB, and HSL editors for one color.
///
/// The caller owns the selected format and color. Channel edits rebuild a
/// candidate from current channels, with alpha rounded through whole percent
/// precision. Alpha input is exposed only when [includeAlpha] is true.
class ColorFields extends StatelessWidget {
  const ColorFields({
    required this.color,
    required this.format,
    required this.includeAlpha,
    required this.enabled,
    required this.onFormatChanged,
    required this.onChanged,
    this.showFormatSelector = true,
    super.key,
  });

  final bool showFormatSelector;
  final Color color;
  final ColorFieldFormat format;
  final bool includeAlpha;
  final bool enabled;
  final ValueChanged<ColorFieldFormat> onFormatChanged;
  final ValueChanged<Color> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: context.spacing.space2,
    children: [
      if (showFormatSelector)
        ChoiceControl<ColorFieldFormat>(
          semanticLabel: "Color format",
          selected: format,
          enabled: enabled,
          choices: const [
            Choice(value: ColorFieldFormat.hex, label: "Hex"),
            Choice(value: ColorFieldFormat.rgb, label: "RGB"),
            Choice(value: ColorFieldFormat.hsl, label: "HSL"),
          ],
          onSelected: onFormatChanged,
        ),
      switch (format) {
        ColorFieldFormat.hex => _HexField(
          color: color,
          includeAlpha: includeAlpha,
          // The selected format already names a field without alpha.
          showTitle: includeAlpha || !showFormatSelector,
          enabled: enabled,
          onChanged: onChanged,
        ),
        ColorFieldFormat.rgb => _RgbFields(
          color: color,
          includeAlpha: includeAlpha,
          enabled: enabled,
          onChanged: onChanged,
        ),
        ColorFieldFormat.hsl => _HslFields(
          color: color,
          includeAlpha: includeAlpha,
          enabled: enabled,
          onChanged: onChanged,
        ),
      },
    ],
  );
}

class _HexField extends StatelessWidget {
  const _HexField({
    required this.color,
    required this.includeAlpha,
    required this.showTitle,
    required this.enabled,
    required this.onChanged,
  });

  final Color color;
  final bool includeAlpha;
  final bool showTitle;
  final bool enabled;
  final ValueChanged<Color> onChanged;

  @override
  Widget build(BuildContext context) {
    final title = includeAlpha ? "ARGB" : "Hex";
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        if (showTitle) ExcludeSemantics(child: SectionTitle(title: title)),
        ValidatedTextField<Color>(
          value: color,
          semanticLabel: title,
          look: FieldLook(
            shape: FieldShape(
              text: Theme.of(context).textTheme.bodyLarge?.technical,
            ),
          ),
          readOnly: !enabled,
          format: FieldFormat.by(
            name: includeAlpha ? "ARGB color" : "RGB color",
            write: (value) => value.formatHex(includeAlpha: includeAlpha),
            read: (text) => parseColorHex(text, includeAlpha: includeAlpha),
            entry: TextEntry(
              formatters: [
                FilteringTextInputFormatter.allow(RegExp("[0-9A-Fa-fxX#]")),
                LengthLimitingTextInputFormatter(includeAlpha ? 10 : 8),
              ],
            ),
          ),
          onChanged: onChanged,
        ),
      ],
    );
  }
}

class _RgbFields extends StatelessWidget {
  const _RgbFields({
    required this.color,
    required this.includeAlpha,
    required this.enabled,
    required this.onChanged,
  });

  final Color color;
  final bool includeAlpha;
  final bool enabled;
  final ValueChanged<Color> onChanged;

  @override
  Widget build(BuildContext context) {
    final alpha = (color.alphaByte * 100 / 255).round();
    return Row(
      spacing: context.spacing.space1,
      children: [
        _ChannelField(
          label: "R",
          labelColor: context.colors.danger,
          value: color.redByte,
          maximum: 255,
          enabled: enabled,
          onChanged: (value) => onChanged(
            colorFromChannels(
              red: value,
              green: color.greenByte,
              blue: color.blueByte,
              alphaPercent: alpha,
            ),
          ),
        ),
        _ChannelField(
          label: "G",
          labelColor: context.colors.success,
          value: color.greenByte,
          maximum: 255,
          enabled: enabled,
          onChanged: (value) => onChanged(
            colorFromChannels(
              red: color.redByte,
              green: value,
              blue: color.blueByte,
              alphaPercent: alpha,
            ),
          ),
        ),
        _ChannelField(
          label: "B",
          labelColor: context.colors.info,
          value: color.blueByte,
          maximum: 255,
          enabled: enabled,
          onChanged: (value) => onChanged(
            colorFromChannels(
              red: color.redByte,
              green: color.greenByte,
              blue: value,
              alphaPercent: alpha,
            ),
          ),
        ),
        if (includeAlpha)
          _ChannelField(
            label: "A%",
            labelColor: context.colors.contentSecondary,
            value: alpha,
            maximum: 100,
            enabled: enabled,
            onChanged: (value) => onChanged(
              colorFromChannels(
                red: color.redByte,
                green: color.greenByte,
                blue: color.blueByte,
                alphaPercent: value,
              ),
            ),
          ),
      ],
    );
  }
}

class _HslFields extends StatelessWidget {
  const _HslFields({
    required this.color,
    required this.includeAlpha,
    required this.enabled,
    required this.onChanged,
  });

  final Color color;
  final bool includeAlpha;
  final bool enabled;
  final ValueChanged<Color> onChanged;

  @override
  Widget build(BuildContext context) {
    final hsl = HSLColor.fromColor(color);
    final alpha = (color.alphaByte * 100 / 255).round();
    Color next({double? hue, double? saturation, double? lightness, int? a}) =>
        colorFromHsl(
          hue: hue ?? hsl.hue,
          saturationPercent: saturation ?? hsl.saturation * 100,
          lightnessPercent: lightness ?? hsl.lightness * 100,
          alphaPercent: a ?? alpha,
        );
    return Row(
      spacing: context.spacing.space1,
      children: [
        _ChannelField(
          label: "H",
          labelColor: context.colors.selection,
          value: hsl.hue.round(),
          maximum: 360,
          enabled: enabled,
          onChanged: (value) => onChanged(next(hue: value.toDouble())),
        ),
        _ChannelField(
          label: "S%",
          labelColor: context.colors.success,
          value: (hsl.saturation * 100).round(),
          maximum: 100,
          enabled: enabled,
          onChanged: (value) => onChanged(next(saturation: value.toDouble())),
        ),
        _ChannelField(
          label: "L%",
          labelColor: context.colors.warning,
          value: (hsl.lightness * 100).round(),
          maximum: 100,
          enabled: enabled,
          onChanged: (value) => onChanged(next(lightness: value.toDouble())),
        ),
        if (includeAlpha)
          _ChannelField(
            label: "A%",
            labelColor: context.colors.contentSecondary,
            value: alpha,
            maximum: 100,
            enabled: enabled,
            onChanged: (value) => onChanged(next(a: value)),
          ),
      ],
    );
  }
}

class _ChannelField extends StatelessWidget {
  const _ChannelField({
    required this.label,
    required this.labelColor,
    required this.value,
    required this.maximum,
    required this.enabled,
    required this.onChanged,
  });

  final String label;
  final Color labelColor;
  final int value;
  final int maximum;
  final bool enabled;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Focus(
      canRequestFocus: false,
      onKeyEvent: (node, event) {
        if (!enabled || event is! KeyDownEvent) {
          return KeyEventResult.ignored;
        }
        final direction = switch (FieldCommands.stepNumber
            .read(event)
            ?.argument) {
          TraversalDirection.up => 1,
          TraversalDirection.down => -1,
          _ => 0,
        };
        if (direction == 0) return KeyEventResult.ignored;
        final step = HeldCommands.biggerSteps.isHeld ? 10 : 1;
        onChanged((value + direction * step).clamp(0, maximum));
        return KeyEventResult.handled;
      },
      child: ValidatedTextField<int>(
        value: value,
        readOnly: !enabled,
        format: FieldFormat.by(
          name: label,
          read: (source) {
            final parsed = int.tryParse(source);
            if (parsed == null || parsed < 0 || parsed > maximum) {
              throw FormatException("Enter a value from 0 to $maximum");
            }
            return parsed;
          },
          entry: TextEntry(
            keyboard: TextInputType.number,
            formatters: [FilteringTextInputFormatter.digitsOnly],
          ),
        ),
        look: FieldLook(
          leading: Text(
            label,
            style: Theme.of(context).textTheme.labelLarge?.copyWith(
              color: labelColor.readableOn(
                WellColors.of(context).fill,
                contrast: identityTextContrast,
              ),
            ),
          ),
          shape: FieldShape(
            align: TextAlign.right,
            padding: EdgeInsets.fromLTRB(
              context.spacing.space1,
              context.spacing.space2,
              9,
              context.spacing.space2,
            ),
          ),
        ),
        onChanged: onChanged,
      ),
    ),
  );
}

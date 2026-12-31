import "package:typewriter_panel/typewriter_panel.dart";

/// How a person types into a field.
class TextEntry {
  const TextEntry({
    this.keyboard = TextInputType.text,
    this.capitalization = TextCapitalization.none,
    this.suggestions = true,
    this.hidden = false,
    this.minLines,
    this.maxLines = 1,
    this.wraps = false,
    this.limit,
    this.limitEnforcement,
    this.formatters = const [],
    this.selectsAll = false,
    this.copied,
  });

  /// The keyboard a phone shows.
  final TextInputType keyboard;
  final TextCapitalization capitalization;
  final bool suggestions;

  /// Shows dots instead of the text.
  final bool hidden;
  final int? minLines;

  /// The most lines before the text scrolls, or null to grow with it.
  final int? maxLines;

  /// Whether one line of text too long for the field goes on below, so all of
  /// it can be read. Enter still finishes it, and it never holds a line break.
  final bool wraps;

  /// The most characters. The field counts them while someone types.
  final int? limit;
  final MaxLengthEnforcement? limitEnforcement;
  final List<TextInputFormatter> formatters;

  /// Whether going in selects the text, so that typing replaces it. For a value
  /// people replace as a whole, such as a number.
  final bool selectsAll;

  /// What a copied part of the text says elsewhere, when that is not the part
  /// itself.
  final String Function(String part)? copied;

  /// The same, but going in selects the text when [selectsAll] is given and
  /// true.
  TextEntry selecting({required bool? selectsAll}) => TextEntry(
    keyboard: keyboard,
    capitalization: capitalization,
    suggestions: suggestions,
    hidden: hidden,
    minLines: minLines,
    maxLines: maxLines,
    wraps: wraps,
    limit: limit,
    limitEnforcement: limitEnforcement,
    formatters: formatters,
    selectsAll: selectsAll ?? this.selectsAll,
    copied: copied,
  );
}

/// The keys of a field, by where the keyboard is.
class FieldKeys {
  const FieldKeys({
    this.always = const [],
    this.typing = const [],
    this.standing = const [],
  });

  /// While standing on the field and while typing in it.
  final List<ActionShortcut> always;

  /// While typing in the field.
  final List<ActionShortcut> typing;

  /// While standing on the field, without typing in it.
  final List<ActionShortcut> standing;
}

/// What a person does in a field, besides changing its value.
class FieldEvents {
  const FieldEvents({
    this.onEnter,
    this.onLeave,
    this.onDismiss,
    this.onCommitted,
    this.onEditingComplete,
  });

  /// Typing starts.
  final VoidCallback? onEnter;

  /// Typing ends, by any way out.
  final VoidCallback? onLeave;

  /// Escape ends the typing. What was typed stays.
  final VoidCallback? onDismiss;

  /// Receives the exact text once typing ended and an input method is done
  /// composing. Never the text a field shows instead of its value.
  final ValueChanged<TextEditingValue>? onCommitted;

  /// Decides where the keyboard goes after Enter. Without it, it goes back to
  /// standing on the field.
  final VoidCallback? onEditingComplete;
}

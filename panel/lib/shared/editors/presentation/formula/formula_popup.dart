import "package:typewriter_panel/typewriter_panel.dart";

/// The name assistive technology reads for the open list of suggestions.
const formulaCompletionsSemanticLabel = "Formula completions";

/// The name assistive technology reads for the explanation of a formula.
const formulaExplanationSemanticLabel = "Formula explanation";

/// What helps at the caret of a formula: the suggestions, what stands there,
/// or what the call around it takes. One of these at a time, so nothing lies on
/// anything else.
class FormulaPopup extends StatelessWidget {
  const FormulaPopup({
    required this.suggestions,
    required this.pointing,
    super.key,
  });

  static const width = 380.0;

  final FormulaSuggestions suggestions;
  final FormulaPointing pointing;

  /// Whether there is anything to help with.
  static bool helps(FormulaSuggestions suggestions, FormulaPointing pointing) =>
      suggestions.isOpen || pointing.remark != null || pointing.hint != null;

  /// Where in the text it belongs. It stays there while a word is typed.
  static int placeOf(
    FormulaSuggestions suggestions,
    FormulaPointing pointing,
  ) => switch ((suggestions.offered.firstOrNull, pointing.remark)) {
    (final entry?, _) => entry.at.start,
    (_, final remark?) => remark.at.start,
    _ => pointing.hintAt,
  };

  @override
  Widget build(BuildContext context) {
    final hint = pointing.hint;
    final remark = suggestions.isOpen ? null : pointing.remark;
    final ground = context.colors.surfaceRaised;
    return TextFieldTapRegion(
      child: Container(
        constraints: const BoxConstraints(maxWidth: width),
        // Beside the edge of the window.
        padding: EdgeInsets.only(right: context.spacing.space2),
        child: MenuSurface(
          child: FormulaGround(
            color: ground,
            child: suggestions.isOpen
                ? _Suggestions(suggestions: suggestions, hint: hint)
                : remark != null
                ? _Remark(remark, onFix: pointing.session.take)
                : hint != null
                ? Padding(
                    padding: EdgeInsets.all(context.spacing.space3),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: context.spacing.space1,
                      children: [
                        _Hint(hint),
                        if (hint.about case final about?)
                          FormulaWords(about, style: _said(context)),
                      ],
                    ),
                  )
                : const SizedBox.shrink(),
          ),
        ),
      ),
    );
  }
}

TextStyle _code(BuildContext context) =>
    Theme.of(context).textTheme.bodyMedium!.technical;

TextStyle _said(BuildContext context) =>
    Theme.of(context).textTheme.bodySmall!
        .copyWith(color: Surface.secondaryForegroundOf(context));

/// A function as it is written, with the argument that comes now lit.
class _Hint extends StatelessWidget {
  const _Hint(this.hint);

  final FormulaCallHint hint;

  @override
  Widget build(BuildContext context) {
    final inks = FormulaInks.of(
      context,
      background: FormulaGround.maybeOf(context),
    );
    final style = _code(context)
        .copyWith(fontSize: 13, color: Surface.secondaryForegroundOf(context));
    final lit = style.strong.copyWith(
      color: context.colors.contentPrimary,
      backgroundColor: inks.mark,
    );
    return Text.rich(
      TextSpan(
        style: style,
        children: [
          TextSpan(text: hint.name, style: inks.styleOf(FormulaInk.function)),
          const TextSpan(text: "("),
          for (final (index, parameter) in hint.parameters.indexed) ...[
            if (index > 0) const TextSpan(text: ", "),
            TextSpan(
              text: parameter,
              style: index == hint.current ? lit : null,
            ),
          ],
          const TextSpan(text: ")"),
          if (hint.gives.isNotEmpty) TextSpan(text: " -> ${hint.gives}"),
        ],
      ),
    );
  }
}

class _Suggestions extends StatelessWidget {
  const _Suggestions({required this.suggestions, required this.hint});

  /// How many entries show at once. The eighth and a half tells that there are
  /// more.
  static const _shown = 7.5;

  final FormulaSuggestions suggestions;
  final FormulaCallHint? hint;

  @override
  Widget build(BuildContext context) {
    final offered = suggestions.offered;
    final highlighted = suggestions.highlighted;
    final chosen = highlighted == null ? null : offered[highlighted];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (hint case final hint?)
          Padding(
            padding: EdgeInsets.fromLTRB(
              context.spacing.space3,
              10,
              context.spacing.space3,
              context.spacing.space1,
            ),
            child: _Hint(hint),
          ),
        Flexible(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight:
                  FormulaEntry.heightOf(context) * _shown + 2 * menuPadding,
            ),
            child: Semantics(
              label: formulaCompletionsSemanticLabel,
              container: true,
              explicitChildNodes: true,
              child: GlidingSelection(
                // Every row is laid out, so the highlight can scroll to any of
                // them.
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(menuPadding),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final (index, entry) in offered.indexed)
                        _SuggestionRow(
                          entry: entry,
                          typed: _typed(entry),
                          highlighted: index == highlighted,
                          onHighlight: () => suggestions.highlight(index),
                          onChosen: () => suggestions.accept(entry),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        if (chosen != null)
          _About(chosen, roomy: offered.any((entry) => entry.headline != null)),
      ],
    );
  }

  /// How much of [entry] is typed already.
  String _typed(FormulaSuggestion entry) {
    final caret = suggestions.session.text.selection.extentOffset;
    return caret < entry.at.start
        ? ""
        : suggestions.session.text.text
              .substring(entry.at.start, caret)
              .replaceFirst(RegExp(r"^\."), "");
  }
}

class _SuggestionRow extends HookWidget {
  const _SuggestionRow({
    required this.entry,
    required this.typed,
    required this.highlighted,
    required this.onHighlight,
    required this.onChosen,
  });

  final FormulaSuggestion entry;
  final String typed;
  final bool highlighted;
  final VoidCallback onHighlight;
  final VoidCallback onChosen;

  @override
  Widget build(BuildContext context) {
    useGlideWhenMarked(marked: highlighted);
    final type = FormulaEntry.typeOf(entry);
    return MouseRegion(
      // A list that scrolls below a resting mouse enters rows without a move.
      onHover: (_) => onHighlight(),
      child: SelectionMark(
        on: highlighted,
        child: Semantics(
          button: true,
          selected: highlighted,
          label: type == null ? entry.label : "${entry.label}  $type",
          onTap: onChosen,
          excludeSemantics: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onChosen,
            child: Shine(
              borderRadius: context.shapes.mediumBorderRadius,
              child: FormulaEntry(entry, typed: typed),
            ),
          ),
        ),
      ),
    );
  }
}

/// One thing to write: what it is, its name with what is [typed] of it lit, and
/// its type.
class FormulaEntry extends StatelessWidget {
  const FormulaEntry(this.entry, {this.typed = "", super.key});

  static const _height = 30.0;

  final FormulaSuggestion entry;
  final String typed;

  static double heightOf(BuildContext context) =>
      _height * max(1, MediaQuery.textScalerOf(context).scale(1));

  /// The type of [entry] or else what it is; null when its label says enough.
  static String? typeOf(FormulaSuggestion entry) =>
      entry.type ??
      switch (entry.ink) {
        FormulaInk.type => "Type",
        FormulaInk.function => "Function",
        _ => null,
      };

  @override
  Widget build(BuildContext context) {
    final inks = FormulaInks.of(
      context,
      background: FormulaGround.maybeOf(context),
    );
    // What a function takes shows once it is highlighted.
    final type = typeOf(entry)?.split(" -> ").last;
    final label = entry.label;
    final from = label.toLowerCase().indexOf(typed.toLowerCase());
    final match = typed.isEmpty || from < 0
        ? TextRange.collapsed(label.length)
        : TextRange(start: from, end: from + typed.length);
    return SizedBox(
      height: heightOf(context),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: context.spacing.space2),
        child: LayoutBuilder(
          builder: (context, room) => Row(
            spacing: 9,
            children: [
              _Kind(entry.ink, inks: inks),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: room.maxWidth * 0.62),
                child: Text.rich(
                  TextSpan(
                    style: _code(context).copyWith(
                      fontSize: 13.5,
                      color: context.colors.contentPrimary,
                    ),
                    children: [
                      TextSpan(text: match.textBefore(label)),
                      TextSpan(
                        text: match.textInside(label),
                        style: inks.styleOf(FormulaInk.function).strong,
                      ),
                      TextSpan(text: match.textAfter(label)),
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (type != null)
                Expanded(
                  child: Text(
                    type,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                    style: _said(context).technical.copyWith(fontSize: 12),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The sign of what an entry is, in the color it gets in the formula.
class _Kind extends StatelessWidget {
  const _Kind(this.ink, {required this.inks});

  final FormulaInk ink;
  final FormulaInks inks;

  @override
  Widget build(BuildContext context) {
    final color = switch (ink) {
      FormulaInk.name ||
      FormulaInk.member => inks.styleOf(FormulaInk.number).color!,
      FormulaInk.local => inks.styleOf(FormulaInk.escape).color!,
      _ => inks.styleOf(ink).color!,
    };
    return Container(
      width: 18,
      height: 18,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: const BorderRadius.all(Radius.circular(5)),
      ),
      child: Icon(
        switch (ink) {
          FormulaInk.function => Icons.functions_rounded,
          FormulaInk.type => Icons.category_outlined,
          FormulaInk.keyword => Icons.account_tree_outlined,
          FormulaInk.local => Icons.label_outline_rounded,
          _ => Icons.data_object_rounded,
        },
        size: 12,
        color: color,
      ),
    );
  }
}

/// What the highlighted entry is for. When it is [roomy] there is always room
/// for a headline and a sentence, so the popup keeps its size while a person
/// goes through the list.
class _About extends StatelessWidget {
  const _About(this.entry, {required this.roomy});

  final FormulaSuggestion entry;
  final bool roomy;

  @override
  Widget build(BuildContext context) {
    final inks = FormulaInks.of(
      context,
      background: FormulaGround.maybeOf(context),
    );
    final type = entry.type;
    final headline = entry.headline;
    final about =
        entry.about ?? (type != null && !entry.isCall ? "Gives `$type`" : null);
    return ColoredBox(
      color: context.colors.contentPrimary.withValues(alpha: 0.04),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minHeight:
              18 + MediaQuery.textScalerOf(context).scale(roomy ? 40 : 18),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: context.spacing.space1,
            children: [
              if (headline != null)
                Text(
                  headline,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: _code(context).copyWith(fontSize: 12.5),
                ),
              if (about != null) FormulaWords(about, style: _said(context)),
              if (entry.example case final example?)
                Text.rich(
                  inkedFormula(
                    FormulaReading.of(example),
                    inks,
                    style: _code(context).copyWith(fontSize: 12.5),
                  ),
                  maxLines: 5,
                  overflow: TextOverflow.ellipsis,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Remark extends StatelessWidget {
  const _Remark(this.remark, {required this.onFix});

  final FormulaRemark remark;
  final ValueChanged<FormulaCorrection> onFix;

  @override
  Widget build(BuildContext context) {
    final meaning = remark.meaning;
    return Semantics(
      label: formulaExplanationSemanticLabel,
      container: true,
      explicitChildNodes: true,
      liveRegion: true,
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 6,
          children: [
            for (final advice in remark.advice) ...[
              FormulaWords(
                advice.message,
                style: Theme.of(context).textTheme.bodyMedium!.copyWith(
                  color: context.colors.contentDanger.readableOn(
                    Surface.colorOf(context),
                  ),
                ),
              ),
              if (advice.fix case final fix?)
                Button(
                  label: fix.does,
                  size: ButtonSize.small,
                  icon: const Icon(Icons.auto_fix_high_rounded),
                  onPressed: () => onFix(fix),
                ),
            ],
            if (meaning != null)
              _Meaning(meaning, about: remark.about, now: remark.now),
          ],
        ),
      ),
    );
  }
}

class _Meaning extends StatelessWidget {
  const _Meaning(this.meaning, {required this.about, required this.now});

  final FormulaMeaning meaning;
  final String? about;
  final String? now;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: context.spacing.space1,
    children: [
      if (meaning.about ?? about case final about?)
        FormulaWords(about, style: Theme.of(context).textTheme.bodyMedium),
      if (meaning.type case final type?)
        Text.rich(
          TextSpan(
            text: "Gives ",
            children: [
              TextSpan(
                text: type,
                style: _code(
                  context,
                ).copyWith(fontSize: 13, color: context.colors.contentPrimary),
              ),
            ],
          ),
          style: _said(context),
        ),
      if (meaning.from case final from?)
        Text("From $from", style: _said(context)),
      if (now case final now?)
        Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 6,
          children: [
            Icon(
              Icons.visibility_outlined,
              size: 14,
              color: context.colors.contentAccent,
            ),
            Flexible(
              child: Text(
                "$now right now",
                style: Theme.of(context).textTheme.bodyMedium!
                    .copyWith(color: context.colors.contentAccent),
              ),
            ),
          ],
        ),
    ],
  );
}

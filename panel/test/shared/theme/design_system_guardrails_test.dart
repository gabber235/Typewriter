import "dart:io";

import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

final exemptions = <Exemption>[
  Exemption(
    "lib/shared/theme/color_scheme.dart",
    RegExp(r"Color\(0xFF(?:12151C|F8F9FC|FF7043)\)|Colors\.orange"),
    "design-system palette seeds",
  ),
  Exemption(
    "lib/features/services/application/service_projection.dart",
    RegExp(r"Colors\.(?:blue|deepPurple|deepOrangeAccent|green)"),
    "service-role identity colors",
  ),
  Exemption(
    "lib/shared/selectables/operations/unbind_operation.dart",
    RegExp(r"Colors\."),
    "editor operation identity color",
  ),
  for (final path in [
    "lib/shared/editors/presentation/portable_renderer/expression_resolution.dart",
  ])
    Exemption(
      path,
      RegExp(r"TextStyle\s*\("),
      "protocol or state supplied text styling",
    ),
  Exemption(
    "lib/shared/editors/presentation/formula/formula_inks.dart",
    RegExp(r"Color\(0x|TextStyle\s*\("),
    "the colors of code, over any text style",
  ),
  Exemption(
    "lib/shared/editors/presentation/markup_text_controller.dart",
    RegExp(r"TextStyle\s*\("),
    "the looks a text asks for, over any text style",
  ),
  Exemption(
    "lib/features/auth/presentation/story/stage/story_colors.dart",
    RegExp(r"Color\(0x"),
    "colors of a drawing that is the same in both themes",
  ),
  Exemption(
    "lib/features/services/presentation/services_picture.dart",
    RegExp(r"Color\(0x"),
    "colors of a drawing that is the same in both themes",
  ),
  Exemption(
    "lib/shared/editors/presentation/components/color_picker/color_picker_surface.dart",
    RegExp(r"Color\(0x"),
    "intrinsic color spectrum",
  ),
  Exemption(
    "lib/shared/editors/presentation/components/color_picker/color_area.dart",
    RegExp(r"Colors\.(?:white|black|black54|transparent)|Color\(0x"),
    "intrinsic color field geometry",
  ),
  Exemption(
    "lib/shared/editors/presentation/components/color_picker/color_slider.dart",
    RegExp(r"Colors\.(?:white|black54)"),
    "contrast over arbitrary colors",
  ),
  Exemption(
    "lib/shared/editors/presentation/components/color_picker/color_value.dart",
    RegExp(r"Color\.fromARGB\("),
    "color value conversion",
  ),
  Exemption(
    "lib/shared/ui/components/button/button_palette.dart",
    RegExp(r"Colors\.(?:white|black|transparent)"),
    "light and shade over arbitrary colors",
  ),
  for (final control in [
    "well",
    "switch",
    "slider",
    "radio",
    "choice_bar",
    "choice_menu",
  ])
    Exemption(
      "lib/shared/ui/components/controls/$control.dart",
      RegExp(r"Colors\.(?:white|black|transparent)"),
      "light and shade over arbitrary colors",
    ),
  Exemption(
    "lib/shared/ui/components/controls/switch.dart",
    RegExp(r"Color\(0x"),
    "the knob is the same light piece in every theme",
  ),
  Exemption(
    "lib/authoring/presentation/player_head.dart",
    RegExp(r"Color\(0x"),
    "the skin, hair and eyes of a drawn face",
  ),
  Exemption(
    "lib/shared/ui/components/controls/checkers.dart",
    RegExp(r"Color\(0x"),
    "alpha checkerboard colors",
  ),
  Exemption(
    "lib/shared/editors/presentation/components/color_picker/color_swatches.dart",
    RegExp(r"Colors\.white"),
    "light behind a color that lets it through",
  ),
  Exemption(
    "lib/shared/ui/components/surface_container.dart",
    RegExp(r"Colors\.transparent"),
    "transparent fill lets the inherited surface show through",
  ),
  Exemption(
    "lib/shared/ui/components/admonition.dart",
    RegExp(r"Colors\.transparent"),
    "transparent material preserves the admonition surface",
  ),
  Exemption(
    "lib/shared/ui/components/surface.dart",
    RegExp(r"TextStyle\s*\(\s*color:\s*selectedForeground\s*\)"),
    "computed foreground is supplied by the surface state",
  ),
  Exemption(
    "lib/shared/editors/presentation/portable_renderer/appearance.dart",
    RegExp(r"Colors\.transparent"),
    "missing presentation fill preserves inherited appearance",
  ),
  Exemption(
    "lib/shared/editors/presentation/presentation_color.dart",
    RegExp(r"Colors\.(?:white|black)"),
    "focus outline and monochrome colors are defined by the presentation protocol",
  ),
  Exemption(
    "lib/shared/graph/presentation/graph_view.dart",
    RegExp(r"Colors\.grey"),
    "custom graph painter geometry",
  ),
  Exemption(
    "lib/features/organizations/presentation/paper_colors.dart",
    RegExp(r"Color\(0x"),
    "the paper of the drawn typewriter looks the same in both themes",
  ),
  Exemption(
    "lib/features/organizations/presentation/desk/desk_colors.dart",
    RegExp(r"Color\(0x"),
    "colors of a drawing that is the same in both themes",
  ),
  Exemption(
    "lib/shared/ui/components/shimmer.dart",
    RegExp(r"BorderRadius\.circular\(8\)"),
    "constructor fallback without a build context",
  ),
  for (final path in [
    "lib/shared/shell/sidebar.dart",
    "lib/shared/shell/sidebar_links.dart",
    "lib/shared/graph/presentation/resizable_element.dart",
    "lib/shared/editors/presentation/timeline/presentation/timeline_plane.dart",
    "lib/features/services/presentation/route.dart",
    "lib/shared/ui/components/grid_selectable_card.dart",
    "lib/shared/ui/components/panel_sheet.dart",
    "lib/shared/ui/components/focus_highlight.dart",
    "lib/features/realms/presentation/realm_suspension.dart",
    "lib/shared/editors/presentation/components/date_time_picker/date_time_calendar.dart",
    "lib/shared/editors/presentation/components/date_time_picker/date_time_calendar_selection_grid.dart",
    "lib/shared/search/presentation/search_result_card.dart",
    "lib/authoring/presentation/resource_drop_target.dart",
  ])
    Exemption(path, RegExp(r"Colors\.transparent"), "intentional transparency"),
  for (final path in [
    "lib/shared/ui/components/panes.dart",
    "lib/shared/editors/presentation/timeline/presentation/timeline_segment_surface.dart",
    "lib/shared/editors/presentation/timeline/presentation/timeline_plane.dart",
    "lib/shared/graph/presentation/graph_surface_painting.dart",
    "lib/shared/ui/components/countdown_badge.dart",
    "lib/shared/ui/components/controls/slider.dart",
    "lib/shared/ui/components/controls/toggle_chip.dart",
    "lib/shared/editors/presentation/components/date_time_picker/date_time_day_cell.dart",
  ])
    Exemption(
      path,
      RegExp(r"(?:Radius|BorderRadius)\.(?:circular|all)"),
      "specialized geometry",
    ),
];

final layoutSpacingExemptions = <Exemption>[
  Exemption(
    "lib/shared/editors/presentation/portable_presentation_expressions.dart",
    RegExp("spacing: 8"),
    "portable layout data cannot depend on theme context",
  ),
  Exemption(
    "lib/shared/shell/custom_appbar.dart",
    RegExp(r"SizedBox\(width: 40\)"),
    "fixed app bar drag geometry",
  ),
  Exemption(
    "lib/shared/ui/components/panes.dart",
    RegExp(r"EdgeInsets\.all\(8\)"),
    "public component fallback without a build context",
  ),
  Exemption(
    "lib/shared/inspector/presentation/inspector.dart",
    RegExp(r"EdgeInsets\.only\(top: 8"),
    "public pane fallback without a build context",
  ),
  Exemption(
    "lib/shared/ui/components/grid_selectable_card.dart",
    RegExp(r"EdgeInsets\.fromLTRB\(14, 12, 14, 12\)"),
    "public card fallback without a build context",
  ),
  Exemption(
    "lib/shared/ui/components/section.dart",
    RegExp(r"EdgeInsets\.all\(8\)"),
    "public section fallback without a build context",
  ),
];

void main() {
  test("every exemption names an existing source file", () {
    expect([
      for (final exemption in [...exemptions, ...layoutSpacingExemptions])
        if (!File(exemption.path).existsSync()) exemption.path,
    ], isEmpty);
  });

  test("handwritten UI uses design system typography, colors, shapes, and spacing", () {
    final violations = <String>[];
    for (final file in Directory(
      "lib",
    ).listSync(recursive: true).whereType<File>()) {
      final path = file.path.replaceAll(Platform.pathSeparator, "/");
      if (!path.endsWith(".dart") ||
          path.endsWith(".g.dart") ||
          path.endsWith(".freezed.dart")) {
        continue;
      }
      final isUi =
          path.contains("/presentation/") ||
          path.contains("/shared/ui/") ||
          path.contains("/application/services.dart");
      if (!isUi) {
        continue;
      }
      final source = file.readAsStringSync();
      final checks = <RegExp>[
        if (path != "lib/shared/theme/typography.dart")
          RegExp(
            r"fontFamily\s*:|(?<![A-Za-z0-9_])(?<!Default)(?<!AnimatedDefault)TextStyle\s*\([^)]*\)",
          ),
        // The bundled fonts are variable and every theme style sets its weight
        // axis, which overrules fontWeight. Set fontVariations instead.
        RegExp(r"\bfontWeight\s*:"),
        // Panel text is never smaller than 12.
        RegExp(r"\bfontSize\s*[:=]\s*(?:\d|1[01])(?:\.\d+)?\b"),
        if (!path.contains("/theme/"))
          RegExp(
            r"\bColors\.[A-Za-z_][A-Za-z0-9_]*|Color\s*\(\s*0x|Color\.from(?:ARGB|RGBO)\s*\(|Color\.from\s*\(",
          ),
        RegExp(
          r"(?:Radius|BorderRadius)\.(?:circular|all)\s*\(\s*(?:const\s+)?(?:Radius\.circular\s*\(\s*)?(?:4|8|12|16)(?:\.0)?\s*\)?\s*\)",
        ),
      ];

      for (final pattern in checks) {
        for (final match in pattern.allMatches(source)) {
          final allowed = exemptions.any(
            (entry) =>
                entry.path == path && entry.pattern.hasMatch(match.group(0)!),
          );
          if (!allowed) violations.add("$path: ${match.group(0)}");
        }
      }
      violations.addAll(
        layoutSpacingViolations(path, source, layoutSpacingExemptions),
      );
    }
    expect(violations, isEmpty, reason: violations.join("\n"));
  });

  test("nothing slides with a widget that can stop the mouse", () {
    // Slide tells why.
    final uses = [
      for (final file in Directory(
        "lib",
      ).listSync(recursive: true).whereType<File>())
        if (file.path.endsWith(".dart") &&
            !file.path.endsWith("/components/slide.dart") &&
            RegExp(r"\b(?:SlideTransition|FractionalTranslation)\(")
                .hasMatch(file.readAsStringSync()))
          file.path,
    ];
    expect(uses, isEmpty, reason: "Use Slide instead.");
  });

  test("only our own components draw with a bare Material one", () {
    const drawn = {
      "lib/dependencies.dart",
      "lib/shared/ui/components/controls/dropdown.dart",
      "lib/shared/ui/input/editor_text_field.dart",
    };
    expect(
      {
        for (final source in ["lib", "widgetbook/lib"])
          for (final file in Directory(source).listSync(recursive: true))
            if (file is File &&
                file.path.endsWith(".dart") &&
                file.readAsStringSync().contains("package:material_ui/"))
              file.path,
      },
      drawn,
      reason:
          "A bare text field does not look, sound or leave with Escape like "
          "ours. Use EditorTextField",
    );
  });

  test("no input uses a floating label", () {
    // A field is named by the fixed title above it.
    final uses = [
      for (final root in ["lib", "widgetbook/lib"])
        for (final file in Directory(
          root,
        ).listSync(recursive: true).whereType<File>())
          if (file.path.endsWith(".dart") &&
              RegExp(r"\b(?:labelText|floatingLabel\w+)\s*:")
                  .hasMatch(file.readAsStringSync()))
            file.path,
    ];
    expect(uses, isEmpty);
  });

  test("a foreground chosen for any color stays readable on it", () {
    // Presentation and search colors come from authored content, so any
    // color can be a background.
    final generator = Generator(235);
    for (final brightness in Brightness.values) {
      for (var index = 0; index < 500; index++) {
        final color = Color(0xFF000000 | generator.integer(0x1000000));
        final foreground = color.onBrightness(brightness);
        final lighter = color.computeLuminance() + 0.05;
        final darker = foreground.computeLuminance() + 0.05;
        final contrast = lighter > darker ? lighter / darker : darker / lighter;
        expect(
          contrast,
          greaterThanOrEqualTo(4.5),
          reason: "$color on ${brightness.name} (seed ${generator.seed})",
        );
      }
    }
  });
}

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/editor/editor_core_info.dart';
import 'package:saber/data/extensions/color_extensions.dart';

/// A paper colour preset, like the paper choices in GoodNotes
/// or Samsung Notes.
///
/// Dark papers are stored as the light colour whose inversion is the
/// displayed colour, with [EditorCoreInfo.paperDark] set to true.
/// That way black ink is shown light on them, just like the existing
/// dark mode, and the note still renders correctly in Saber.
class PaperStyle {
  const new({
    required this.id,
    required this.name,
    required this.displayColor,
    required this.dark,
  });

  final String id;
  final String name;

  /// The colour the user sees, or null for "follow the app theme".
  final Color? displayColor;

  /// Whether ink is inverted (light) on this paper.
  /// Null means "follow the app theme".
  final bool? dark;

  bool get isAuto => displayColor == null;

  /// The colour to store in [EditorCoreInfo.backgroundColor].
  Color? get storedColor {
    final color = displayColor;
    if (color == null) return null;
    return dark == true ? color.withInversion() : color;
  }

  static const auto = PaperStyle(
    id: 'auto',
    name: 'Auto',
    displayColor: null,
    dark: null,
  );

  static const all = <PaperStyle>[
    auto,
    PaperStyle(
      id: 'white',
      name: 'White',
      displayColor: Color(0xFFFFFFFF),
      dark: false,
    ),
    PaperStyle(
      id: 'cream',
      name: 'Cream',
      displayColor: Color(0xFFFBF5E6),
      dark: false,
    ),
    PaperStyle(
      id: 'yellow',
      name: 'Yellow',
      displayColor: Color(0xFFFFF6C2),
      dark: false,
    ),
    PaperStyle(
      id: 'mint',
      name: 'Mint',
      displayColor: Color(0xFFE6F4EA),
      dark: false,
    ),
    PaperStyle(
      id: 'sky',
      name: 'Sky',
      displayColor: Color(0xFFE5F0FA),
      dark: false,
    ),
    PaperStyle(
      id: 'gray',
      name: 'Gray',
      displayColor: Color(0xFFE4E4E7),
      dark: false,
    ),
    PaperStyle(
      id: 'slate',
      name: 'Slate',
      displayColor: Color(0xFF3A3F47),
      dark: true,
    ),
    PaperStyle(
      id: 'charcoal',
      name: 'Charcoal',
      displayColor: Color(0xFF26272B),
      dark: true,
    ),
    PaperStyle(
      id: 'navy',
      name: 'Navy',
      displayColor: Color(0xFF1C2A3E),
      dark: true,
    ),
    PaperStyle(
      id: 'chalkboard',
      name: 'Chalkboard',
      displayColor: Color(0xFF22392C),
      dark: true,
    ),
    PaperStyle(
      id: 'black',
      name: 'Black',
      displayColor: Color(0xFF000000),
      dark: true,
    ),
  ];

  static PaperStyle byId(String id) =>
      all.firstWhere((style) => style.id == id, orElse: () => auto);

  /// Finds the preset that matches a note, or null for a custom colour.
  static PaperStyle? of(EditorCoreInfo coreInfo) {
    for (final style in all) {
      if (style.storedColor?.toARGB32() ==
              coreInfo.backgroundColor?.toARGB32() &&
          style.dark == coreInfo.paperDark) {
        return style;
      }
    }
    return null;
  }

  void applyTo(EditorCoreInfo coreInfo) {
    coreInfo.backgroundColor = storedColor;
    coreInfo.paperDark = dark;
  }
}

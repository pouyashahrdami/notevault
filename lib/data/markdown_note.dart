import 'package:intl/intl.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/pages/editor/editor.dart';

/// Typed notes stored as plain Markdown (`.md`) files.
///
/// Handwritten notes are referred to by their path without the `.sbn2`
/// extension. Markdown notes keep their `.md` extension in the path, so
/// code can tell the two apart from the path alone.
abstract final class MarkdownNote {
  static const extension = '.md';

  static bool isMarkdown(String path) =>
      path.toLowerCase().endsWith(extension);

  /// The extension to append to a note path to get its file path.
  static String fileExtensionFor(String notePath) =>
      isMarkdown(notePath) ? '' : Editor.extension;

  /// The note name to show in the UI, e.g. `/Coding/Dart.md` -> `Dart`.
  static String displayName(String notePath) {
    var name = notePath.substring(notePath.lastIndexOf('/') + 1);
    if (isMarkdown(name)) {
      name = name.substring(0, name.length - extension.length);
    }
    return name;
  }

  /// A unique path like `/folder/25-12-15 Notes.md`.
  static String newFilePath(String parentPath, [String? name]) {
    if (!parentPath.endsWith('/')) parentPath += '/';
    name ??= '${DateFormat('yy-MM-dd').format(DateTime.now())} Notes';
    return uniquePath('$parentPath$name$extension');
  }

  /// Appends " (2)", " (3)"… before `.md` until no file has that path.
  /// [currentPath] is treated as free (for renaming a file to itself).
  static String uniquePath(String path, {String? currentPath}) {
    assert(isMarkdown(path));
    final base = path.substring(0, path.length - extension.length);
    var candidate = path;
    for (var i = 2; ; i++) {
      if (candidate == currentPath || !FileManager.doesFileExist(candidate)) {
        return candidate;
      }
      candidate = '$base ($i)$extension';
    }
  }

  /// A short plain-text preview for note cards.
  static String previewText(String markdown, {int maxChars = 400}) {
    final lines = markdown
        .split('\n')
        .map(
          (l) => l
              .replaceFirst(RegExp(r'^\s{0,3}#{1,6}\s+'), '')
              .replaceFirst(RegExp(r'^\s*[-*+]\s+\[[xX]\]\s+'), '✓ ')
              .replaceFirst(RegExp(r'^\s*[-*+]\s+\[ \]\s+'), '○ ')
              .replaceFirst(RegExp(r'^\s*[-*+]\s+'), '• ')
              .replaceFirst(RegExp(r'^\s*>\s?'), '')
              .replaceAll(RegExp(r'[*_`~]'), ''),
        )
        .where((l) => l.trim().isNotEmpty && !l.startsWith('```'));
    final text = lines.join('\n');
    return text.length <= maxChars ? text : '${text.substring(0, maxChars)}…';
  }
}

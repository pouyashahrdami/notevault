import 'dart:convert';

import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/markdown_note.dart';

class NoteSearchResult {
  const new({
    required this.path,
    required this.nameMatches,
    required this.snippet,
    required this.lastModified,
  });

  /// Note path (handwritten notes without extension, Markdown with `.md`).
  final String path;

  /// Whether every search word appears in the note's name or folder.
  final bool nameMatches;

  /// Text around the first match inside a Markdown note, if any.
  final String? snippet;

  final DateTime lastModified;

  bool get isMarkdown => MarkdownNote.isMarkdown(path);

  /// Folder of the note, e.g. `/Books/` -> `Books`, `/` -> ``.
  String get folder {
    final slash = path.lastIndexOf('/');
    return slash <= 0 ? '' : path.substring(1, slash);
  }
}

/// Searches note names and folders, and the text of Markdown notes.
abstract final class NoteSearch {
  /// Markdown text cached by path and last-modified time.
  static final _textCache = <String, (DateTime, String)>{};

  static List<String> terms(String query) => query
      .toLowerCase()
      .split(RegExp(r'\s+'))
      .where((t) => t.isNotEmpty)
      .toList();

  static Future<List<NoteSearchResult>> search(String query) async {
    final words = terms(query);
    if (words.isEmpty) return const [];

    final paths = await FileManager.getAllFiles();
    final results = <NoteSearchResult>[];
    for (final path in paths) {
      final isMarkdown = MarkdownNote.isMarkdown(path);
      final filePath = path + MarkdownNote.fileExtensionFor(path);
      final modified = FileManager.lastModified(filePath);
      final name = path.toLowerCase();

      final text = isMarkdown ? await _readText(filePath, modified) : '';
      final haystack = '$name\n${text.toLowerCase()}';
      if (!words.every(haystack.contains)) continue;

      final nameMatches = words.every(name.contains);
      results.add(
        NoteSearchResult(
          path: path,
          nameMatches: nameMatches,
          snippet: isMarkdown
              ? snippetFor(
                  MarkdownNote.previewText(text, maxChars: 1 << 30),
                  words,
                )
              : null,
          lastModified: modified,
        ),
      );
    }

    results.sort((a, b) {
      if (a.nameMatches != b.nameMatches) return a.nameMatches ? -1 : 1;
      return b.lastModified.compareTo(a.lastModified);
    });
    return results;
  }

  static Future<String> _readText(String filePath, DateTime modified) async {
    final cached = _textCache[filePath];
    if (cached != null && cached.$1 == modified) return cached.$2;
    final bytes = await FileManager.readFile(filePath, retries: 0);
    final text = bytes == null ? '' : utf8.decode(bytes, allowMalformed: true);
    _textCache[filePath] = (modified, text);
    return text;
  }

  /// About [radius] characters either side of the first matching word,
  /// on one line. Null when no word is found in [text].
  static String? snippetFor(
    String text,
    List<String> words, {
    int radius = 60,
  }) {
    final lower = text.toLowerCase();
    var index = -1;
    for (final w in words) {
      final i = lower.indexOf(w);
      if (i != -1 && (index == -1 || i < index)) index = i;
    }
    if (index == -1) return null;
    final start = (index - radius).clamp(0, text.length);
    final end = (index + radius * 2).clamp(0, text.length);
    final body = text
        .substring(start, end)
        .replaceAll(RegExp(r'[#*_`>]'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return '${start > 0 ? '…' : ''}$body${end < text.length ? '…' : ''}';
  }
}

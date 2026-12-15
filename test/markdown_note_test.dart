import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/markdown_note.dart';
import 'package:saber/pages/markdown/markdown_editor.dart';

void main() {
  group('MarkdownNote', () {
    test('recognises markdown paths', () {
      expect(MarkdownNote.isMarkdown('/a/b.md'), isTrue);
      expect(MarkdownNote.isMarkdown('/a/B.MD'), isTrue);
      expect(MarkdownNote.isMarkdown('/a/b'), isFalse);
      expect(MarkdownNote.isMarkdown('/a/b.sbn2'), isFalse);
    });

    test('file extension for note paths', () {
      expect(MarkdownNote.fileExtensionFor('/x.md'), '');
      expect(MarkdownNote.fileExtensionFor('/x'), '.sbn2');
    });

    test('display name strips folder and .md', () {
      expect(MarkdownNote.displayName('/Coding/Dart notes.md'), 'Dart notes');
      expect(MarkdownNote.displayName('/Coding/Sketch'), 'Sketch');
    });

    test('preview text strips markdown syntax', () {
      const src = '# Title\n\n- item\n- [ ] task\n- [x] done\n'
          '> quote\n```\ncode fence\n```\n**bold** and `code`';
      expect(
        MarkdownNote.previewText(src),
        'Title\n• item\n○ task\n✓ done\nquote\ncode fence\nbold and code',
      );
    });

    test('preview text is truncated', () {
      final long = 'a' * 1000;
      expect(MarkdownNote.previewText(long, maxChars: 10), '${'a' * 10}…');
    });
  });

  group('previewSource', () {
    test('separates bullet lists from checklists', () {
      expect(
        previewSource('- one\n- two\n\n- [ ] task\n  - [x] sub'),
        '- one\n- two\n\n* [ ] task\n  * [x] sub',
      );
    });

    test('leaves code fences alone', () {
      const src = '```\n- [ ] not a task\n```';
      expect(previewSource(src), src);
    });
  });
}

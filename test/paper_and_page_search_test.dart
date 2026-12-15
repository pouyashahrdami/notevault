import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/page_sidebar.dart';
import 'package:saber/data/editor/editor_core_info.dart';
import 'package:saber/data/editor/paper_style.dart';
import 'package:saber/data/extensions/color_extensions.dart';
import 'package:saber/data/prefs.dart';

void main() {
  setUpAll(() => stows.editorAutoInvert.value = true);

  group('PaperStyle', () {
    test('dark papers display the colour the user picked', () {
      for (final style in PaperStyle.all.where((s) => s.dark ?? false)) {
        final shown = style.storedColor!.withInversion();
        expect(
          shown.toARGB32(),
          closeTo(style.displayColor!.toARGB32(), 0x00030303),
          reason: style.name,
        );
      }
    });

    test('applying a style is recognised again', () {
      final info = EditorCoreInfo(filePath: '/test');
      for (final style in PaperStyle.all) {
        style.applyTo(info);
        expect(PaperStyle.of(info)?.id, style.id);
      }
    });

    test('fixed paper overrides the app theme', () {
      final info = EditorCoreInfo(filePath: '/test');
      PaperStyle.auto.applyTo(info);
      expect(info.shouldInvert(Brightness.dark), isTrue);
      expect(info.shouldInvert(Brightness.light), isFalse);

      PaperStyle.byId('cream').applyTo(info);
      expect(info.shouldInvert(Brightness.dark), isFalse);

      PaperStyle.byId('chalkboard').applyTo(info);
      expect(info.shouldInvert(Brightness.light), isTrue);
    });
  });

  group('PageSearchHit.findAll', () {
    test('finds every match, case-insensitive, with context', () {
      final hits = PageSearchHit.findAll(
        'The 48 Laws of Power.\nLaw 1: never outshine the master. law 2',
        'LAW',
        pageIndex: 3,
        radius: 5,
      );
      expect(hits, hasLength(3));
      expect(hits.every((h) => h.pageIndex == 3), isTrue);
      for (final hit in hits) {
        expect(
          hit.snippet.substring(hit.matchStart, hit.matchEnd).toLowerCase(),
          'law',
        );
      }
    });

    test('empty query finds nothing', () {
      expect(PageSearchHit.findAll('abc', '  ', pageIndex: 0), isEmpty);
    });
  });
}

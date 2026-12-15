import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:saber/components/canvas/image/editor_image.dart';
import 'package:saber/data/editor/editor_core_info.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/editor/paper_style.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/pages/editor/editor.dart';

/// Turns PDF files into notes without opening the editor,
/// so many PDFs (or a whole folder tree of them) can be imported at once.
abstract final class PdfImport {
  static final log = Logger('PdfImport');

  /// Name of the folder, inside the app's external files directory,
  /// that is checked for PDFs to import (see [importInbox]).
  static const inboxName = 'Import';

  /// Imports one PDF as a new note in [parentDir]
  /// (which must start and end with a slash).
  ///
  /// Returns the new note's path (without extension), or null if the PDF
  /// has no pages or couldn't be read.
  static Future<String?> importPdf(String pdfPath, String parentDir) async {
    assert(parentDir.startsWith('/') && parentDir.endsWith('/'));

    final fileName = p.basenameWithoutExtension(pdfPath).trim();
    final notePath = await FileManager.suffixFilePathToMakeItUnique(
      '$parentDir${fileName.isEmpty ? 'PDF' : fileName}',
    );

    final coreInfo = EditorCoreInfo(filePath: notePath);
    try {
      // Show the PDF as it is printed, whatever the app theme.
      PaperStyle.byId('white').applyTo(coreInfo);

      final PdfDocument document = await coreInfo.assetCache.pdfDocumentCache
          .load(pdfPath);
      if (document.pages.isEmpty) return null;

      final pdfFile = File(pdfPath);
      for (final pdfPage in document.pages) {
        final pageSize = EditorPage.normalizePageSize(
          pdfPage.width,
          pdfPage.height,
        );
        final pageIndex = coreInfo.pages.length;
        coreInfo.pages.add(
          EditorPage(
            size: pageSize,
            backgroundImage: PdfEditorImage(
              id: coreInfo.nextImageId++,
              assetCache: coreInfo.assetCache,
              pdfBytes: null,
              pdfFile: pdfFile,
              pdfPage: pdfPage.pageNumber - 1,
              pageIndex: pageIndex,
              pageSize: pageSize,
              onMoveImage: null,
              onDeleteImage: null,
              onMiscChange: null,
              newImage: false,
              dstRect:
                  ui.Offset.zero & EditorImage.resize(pdfPage.size, pageSize),
              naturalSize: pdfPage.size,
            ),
          ),
        );
      }
      // Like a note imported in the editor: an empty page to keep writing on.
      coreInfo.pages.add(EditorPage(size: coreInfo.pages.last.size));

      final (bson, assets) = coreInfo.saveToBinary(currentPageIndex: 0);
      final filePath = notePath + Editor.extension;
      await FileManager.writeFile(filePath, bson, awaitWrite: true);
      for (var i = 0; i < assets.length; ++i) {
        await FileManager.writeFile(
          '$filePath.$i',
          await assets.getBytes(i),
          awaitWrite: true,
        );
      }

      final thumbnail = await _renderThumbnail(document.pages.first);
      if (thumbnail != null) {
        await FileManager.writeFile('$filePath.p', thumbnail, awaitWrite: true);
      }
      stows.fixedPaperNotes.value = {
        ...stows.fixedPaperNotes.value,
        notePath,
      }.toList();

      return notePath;
    } catch (e, st) {
      log.severe('Failed to import $pdfPath: $e', e, st);
      return null;
    } finally {
      coreInfo.dispose();
    }
  }

  /// Renders the top of [page] as a PNG for the home screen.
  static Future<Uint8List?> _renderThumbnail(PdfPage page) async {
    try {
      if (!page.isLoaded) {
        await page.document.loadPagesProgressively(
          startPageNumber: page.pageNumber,
        );
      }
      final loaded = page.document.pages[page.pageNumber - 1];
      const width = 720;
      final height = (width * loaded.height / loaded.width).round();
      final rendered = await loaded.render(
        width: width,
        height: height,
        fullWidth: width.toDouble(),
        fullHeight: height.toDouble(),
        backgroundColor: 0xffffffff,
      );
      if (rendered == null) return null;
      try {
        final ui.Image image = await rendered.createImage();
        try {
          final png = await image.toByteData(format: ui.ImageByteFormat.png);
          return png?.buffer.asUint8List();
        } finally {
          image.dispose();
        }
      } finally {
        rendered.dispose();
      }
    } catch (e) {
      log.warning('Failed to render thumbnail: $e');
      return null;
    }
  }

  /// Imports every PDF under [rootDir], recreating its sub-folders
  /// inside [parentDir]. Returns how many PDFs were imported.
  ///
  /// When [deleteImported] is true, each PDF is deleted after it's imported
  /// (used for the app's own inbox folder).
  static Future<int> importFolder(
    Directory rootDir,
    String parentDir, {
    bool deleteImported = false,
    void Function(int done, int total, String name)? onProgress,
  }) async {
    final pdfs =
        rootDir
            .listSync(recursive: true, followLinks: false)
            .whereType<File>()
            .where((f) => f.path.toLowerCase().endsWith('.pdf'))
            .toList()
          ..sort((a, b) => a.path.compareTo(b.path));

    var imported = 0;
    for (final (i, pdf) in pdfs.indexed) {
      final relativeDir = p.dirname(p.relative(pdf.path, from: rootDir.path));
      final targetDir = relativeDir == '.'
          ? parentDir
          : '$parentDir${p.split(relativeDir).join('/')}/';
      onProgress?.call(i, pdfs.length, p.basename(pdf.path));
      if (targetDir != parentDir) {
        await FileManager.createFolder(targetDir);
      }
      final notePath = await importPdf(pdf.path, targetDir);
      if (notePath == null) continue;
      imported++;
      if (deleteImported) await pdf.delete();
    }
    onProgress?.call(pdfs.length, pdfs.length, '');
    return imported;
  }

  /// The app's inbox folders on Android: PDFs copied into
  /// `Android/data/<app id>/files/Import` or the app's private
  /// `files/Import` folder (with sub-folders) are imported by [importInbox].
  static Future<List<Directory>> inboxDirectories() async {
    if (!Platform.isAndroid) return const [];
    return [
      Directory(
        p.join((await getApplicationSupportDirectory()).path, inboxName),
      ),
      if (await getExternalStorageDirectory() case final external?)
        Directory(p.join(external.path, inboxName)),
    ];
  }

  static bool _hasPdfs(Directory dir) {
    try {
      return dir.existsSync() &&
          dir
              .listSync(recursive: true)
              .any((e) => e is File && e.path.toLowerCase().endsWith('.pdf'));
    } on FileSystemException catch (e) {
      // e.g. a folder made by another user (adb) that the app can't list
      log.warning('Cannot read import folder ${dir.path}: $e');
      return false;
    }
  }

  static var _importingInbox = false;

  /// Imports anything waiting in [inboxDirectories] into the root folder,
  /// then removes the imported files. Returns null if there was nothing.
  static Future<int?> importInbox({
    void Function(int done, int total, String name)? onProgress,
  }) async {
    if (_importingInbox) return null;
    final inboxes = [
      for (final dir in await inboxDirectories())
        if (_hasPdfs(dir)) dir,
    ];
    if (inboxes.isEmpty) return null;

    _importingInbox = true;
    try {
      var count = 0;
      for (final inbox in inboxes) {
        count += await importFolder(
          inbox,
          '/',
          deleteImported: true,
          onProgress: onProgress,
        );
        // Remove the now-empty folders.
        try {
          final leftovers = inbox
              .listSync(recursive: true)
              .whereType<File>()
              .isNotEmpty;
          if (!leftovers) await inbox.delete(recursive: true);
        } on FileSystemException catch (_) {}
      }
      return count;
    } finally {
      _importingInbox = false;
    }
  }
}

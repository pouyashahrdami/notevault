import 'dart:io';

import 'package:abstract_sync/abstract_sync.dart';
import 'package:flutter/foundation.dart';
import 'package:logging/logging.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/gdrive/drive_store.dart';
import 'package:saber/data/prefs.dart';

/// Syncs the local notes folder with `My Drive/NoteVault`.
///
/// Files are stored unencrypted with their real names and folders,
/// so notes (and Markdown notes in particular) stay readable in Drive.
/// An empty remote file is a tombstone meaning "deleted".
final syncer = Syncer<SaberSyncInterface, SaberSyncFile, File, DriveRemoteFile>(
  const SaberSyncInterface(),
  failureTimeout: const Duration(seconds: 4),
);

class SaberSyncInterface
    extends AbstractSyncInterface<SaberSyncFile, File, DriveRemoteFile> {
  const SaberSyncInterface();

  static final log = Logger('SaberSyncInterface');
  static DriveStore get store => DriveStore.instance;

  /// Whether the last listing succeeded, so [findLocalChanges]
  /// can tell "nothing in Drive yet" apart from "haven't listed".
  static var _listedOnce = false;

  @override
  bool areRemoteFilesEqual(DriveRemoteFile a, DriveRemoteFile b) =>
      a.path == b.path;

  @override
  bool areLocalFilesEqual(File a, File b) => a.path == b.path;

  @override
  Future<List<SaberSyncFile>> findLocalChanges() async {
    if (!stows.loggedIn) return const [];
    for (var tries = 0; tries < 50 && !_listedOnce; ++tries) {
      // Wait for [findRemoteChanges] to list Drive first
      await Future.delayed(const Duration(milliseconds: 200));
    }
    if (!_listedOnce) return const [];

    final syncFiles = <SaberSyncFile>[];
    final root = FileManager.getRootDirectory();
    if (!root.existsSync()) return syncFiles;
    await for (final localFile in root.list(recursive: true)) {
      if (localFile is! File) continue;
      if (_isIgnoredLocal(localFile.path)) continue;

      final syncFile = await getSyncFileFromLocalFile(localFile);
      final bestFile = await getBestFile(
        syncFile,
        onLocalFileNotFound: .local,
        onEqualFiles: .remote,
      );
      if (bestFile == .local) syncFiles.add(syncFile);
    }
    return syncFiles;
  }

  @override
  Future<List<SaberSyncFile>> findRemoteChanges() async {
    if (!stows.loggedIn) return const [];

    final Map<String, DriveRemoteFile> remote;
    try {
      remote = await store.listAll();
      _listedOnce = true;
    } on DriveNotSignedInException {
      return const [];
    } on SocketException catch (e) {
      log.info('findRemoteChanges: offline ($e)');
      return const [];
    } catch (e, st) {
      log.severe('findRemoteChanges: failed to list Drive: $e', e, st);
      return const [];
    }

    final changedFiles = <SaberSyncFile>[];
    for (final remoteFile in remote.values) {
      final syncFile = await getSyncFileFromRemoteFile(remoteFile);
      final bestFile = await getBestFile(
        syncFile,
        onLocalFileNotFound: .remote,
        onEqualFiles: .local,
      );
      if (bestFile != .remote) continue;

      final remotelyDeleted = remoteFile.size <= 0;
      final locallyDeleted = stows.fileSyncAlreadyDeleted.value.contains(
        syncFile.relativeLocalPath,
      );
      if (remotelyDeleted &&
          (locallyDeleted || !syncFile.localFile.existsSync())) {
        continue;
      }
      changedFiles.add(syncFile);
    }

    // Download previews (note.sbn2.p) before their notes so the
    // home screen fills in quickly.
    changedFiles.sort((a, b) {
      final ap = a.remotePath.endsWith('.p') ? 0 : 1;
      final bp = b.remotePath.endsWith('.p') ? 0 : 1;
      return ap.compareTo(bp);
    });
    return changedFiles;
  }

  static String relativePathOf(File localFile) => localFile.path
      .substring(FileManager.documentsDirectory.length)
      // Compensate for Windows using backslashes
      .replaceAll(Platform.pathSeparator, '/');

  @override
  Future<SaberSyncFile> getSyncFileFromLocalFile(File localFile) async {
    final relativePath = relativePathOf(localFile);
    assert(relativePath.startsWith('/'));
    return SaberSyncFile(
      remoteFile: store.remoteFiles[relativePath],
      remotePath: relativePath,
      localFile: localFile,
    );
  }

  @override
  Future<SaberSyncFile> getSyncFileFromRemoteFile(
    DriveRemoteFile remoteFile,
  ) async {
    final localFile = FileManager.getFile(remoteFile.path);
    return SaberSyncFile(remoteFile: remoteFile, localFile: localFile);
  }

  @override
  Future<Uint8List> downloadRemoteFile(SaberSyncFile file) async {
    final remote = file.remoteFile ?? store.remoteFiles[file.remotePath];
    if (remote == null || remote.size <= 0) {
      // Deleted file, handled in [writeLocalFile]
      return Uint8List(0);
    }
    return store.download(remote);
  }

  @override
  Future<void> writeLocalFile(
    SaberSyncFile file,
    Uint8List bytes, {
    @visibleForTesting bool awaitWrite = false,
  }) async {
    if (bytes.isEmpty) {
      // Remote file was deleted
      await FileManager.deleteFile(file.relativeLocalPath, alsoUpload: false);
      stows.fileSyncAlreadyDeleted.value.add(file.relativeLocalPath);
      stows.fileSyncAlreadyDeleted.notifyListeners();
      return;
    }

    await FileManager.writeFile(
      file.relativeLocalPath,
      bytes,
      awaitWrite: awaitWrite,
      alsoUpload: false,
      // Local file should have the same last modified date as remote
      lastModified: file.remoteFile?.lastModified,
    );
  }

  @override
  Future<Uint8List> readLocalFile(SaberSyncFile file) async {
    // A missing local file is uploaded as an empty tombstone.
    return file.localFile.existsSync()
        ? await file.localFile.readAsBytes()
        : Uint8List(0);
  }

  @override
  Future<void> uploadRemoteFile(SaberSyncFile file, Uint8List bytes) async {
    DateTime lastModified;
    try {
      lastModified = file.localFile.lastModifiedSync();
    } on FileSystemException {
      lastModified = DateTime.now();
    }
    if (lastModified.isBefore(stows.fileSyncResyncEverythingDate.value)) {
      lastModified = stows.fileSyncResyncEverythingDate.value;
    }

    file.remoteFile = await store.upload(
      file.remotePath,
      bytes,
      lastModified: lastModified,
    );
  }

  /// Returns the best file to keep, local or remote.
  ///
  /// If the local file doesn't exist, [onLocalFileNotFound] is returned.
  ///
  /// If the remote and local files have the same last modified date,
  /// [onEqualFiles] is returned.
  static Future<BestFile> getBestFile(
    SaberSyncFile file, {
    required BestFile onLocalFileNotFound,
    required BestFile onEqualFiles,
    bool preferCache = true,
  }) async {
    if (!file.localFile.existsSync()) {
      // We either have a new remote file or a deleted local file
      return onLocalFileNotFound;
    }

    if (!preferCache) {
      try {
        await store.listAll();
      } catch (e) {
        log.info('getBestFile: could not refresh listing: $e');
      }
    }
    file.remoteFile = store.remoteFiles[file.remotePath] ?? file.remoteFile;

    final lastModifiedRemote = file.remoteFile?.lastModified;
    if (lastModifiedRemote == null) {
      // Remote file doesn't exist, keep local
      return .local;
    } else if (lastModifiedRemote.isBefore(
      stows.fileSyncResyncEverythingDate.value,
    )) {
      // If we've prompted a full resync at [resyncEverythingDate],
      // keep the local file if it was modified before [resyncEverythingDate]
      return .local;
    }

    // File exists locally, check if it's newer than the remote file
    final lastModifiedLocal = file.localFile.lastModifiedSync();
    if (lastModifiedRemote.difference(lastModifiedLocal).abs() <
        const Duration(milliseconds: 500)) {
      return onEqualFiles;
    } else if (lastModifiedRemote.isAfter(lastModifiedLocal)) {
      return .remote;
    } else {
      return .local;
    }
  }

  static bool _isIgnoredLocal(String path) {
    final name = path.substring(path.lastIndexOf(Platform.pathSeparator) + 1);
    // Temp files written by FileManager and OS metadata files.
    return name.startsWith('.') || name.endsWith('.tmp');
  }

  /// Forget cached Drive state (e.g. after signing out).
  static void reset() {
    _listedOnce = false;
    store.reset();
  }
}

class SaberSyncFile extends AbstractSyncFile<File, DriveRemoteFile> {
  late final relativeLocalPath = SaberSyncInterface.relativePathOf(localFile);

  late String remotePath;

  SaberSyncFile({
    required super.remoteFile,
    String? remotePath,
    required super.localFile,
  }) : assert(
         remotePath != null || remoteFile != null,
         'At least one of remotePath or remoteFile must be provided',
       ) {
    this.remotePath = remotePath ?? remoteFile!.path;
  }

  static Future<SaberSyncFile> relative(String relativeFilePath) {
    final localFile = FileManager.getFile(relativeFilePath);
    return const SaberSyncInterface().getSyncFileFromLocalFile(localFile);
  }

  @override
  String toString() =>
      'SaberSyncFile(local: $relativeLocalPath, remote: $remotePath)';

  @override
  bool operator ==(Object other) =>
      other is SaberSyncFile && other.localFile.path == localFile.path;

  @override
  int get hashCode => localFile.path.hashCode;
}

extension SaberSyncerComponent on SyncerComponent {
  Future<bool> enqueueRel(String relativeFilePath) async {
    if (!stows.loggedIn) return false;

    final syncFile = await SaberSyncFile.relative(relativeFilePath);
    return enqueue(syncFile: syncFile);
  }
}

enum BestFile { local, remote }

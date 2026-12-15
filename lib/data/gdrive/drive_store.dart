import 'dart:async';
import 'dart:typed_data';

import 'package:googleapis/drive/v3.dart' as drive;
import 'package:logging/logging.dart';
import 'package:saber/data/gdrive/gdrive_auth.dart';
import 'package:saber/data/gdrive/gdrive_config.dart';

/// A file in the NoteVault folder in Google Drive.
class DriveRemoteFile {
  const DriveRemoteFile({
    required this.id,
    required this.path,
    required this.size,
    required this.lastModified,
  });

  /// Drive file id.
  final String id;

  /// Path relative to the NoteVault folder, starting with a slash,
  /// e.g. `/Books/Clean Code.sbn2`. Mirrors the local relative path.
  final String path;

  /// Size in bytes. An empty file marks a deleted note (a tombstone).
  final int size;

  final DateTime? lastModified;

  @override
  String toString() => 'DriveRemoteFile($path, $size bytes, $lastModified)';
}

class DriveNotSignedInException implements Exception {
  const DriveNotSignedInException();
  @override
  String toString() => 'Not signed in to Google Drive';
}

/// Mirrors the local notes folder into `My Drive/NoteVault`,
/// keeping the same folder structure and readable file names.
class DriveStore {
  DriveStore._();
  static final instance = DriveStore._();

  static final log = Logger('DriveStore');
  static const _folderMime = 'application/vnd.google-apps.folder';
  static const _fileFields = 'id,name,mimeType,parents,size,modifiedTime';

  /// Folder path ('' for root, '/a', '/a/b') to Drive folder id.
  final _folderIds = <String, String>{};
  final _folderLocks = <String, Future<String>>{};

  /// Last listing, by relative path.
  final remoteFiles = <String, DriveRemoteFile>{};

  void reset() {
    _folderIds.clear();
    _folderLocks.clear();
    remoteFiles.clear();
  }

  /// Runs [action] with a Drive API, retrying once with a new token on 401.
  Future<T> _withApi<T>(Future<T> Function(drive.DriveApi api) action) async {
    for (var attempt = 0; ; attempt++) {
      final client = await GDriveAuth.client();
      if (client == null) throw const DriveNotSignedInException();
      try {
        return await action(drive.DriveApi(client));
      } on drive.DetailedApiRequestError catch (e) {
        if (e.status == 401 && attempt == 0) {
          await GDriveAuth.invalidateToken();
          continue;
        }
        rethrow;
      } finally {
        client.close();
      }
    }
  }

  static String _q(String s) => s.replaceAll(r'\', r'\\').replaceAll("'", r"\'");

  Future<String> _rootId(drive.DriveApi api) async {
    final cached = _folderIds[''];
    if (cached != null) return cached;

    final list = await api.files.list(
      q:
          "name = '${_q(GDriveConfig.rootFolderName)}' and "
          "mimeType = '$_folderMime' and 'root' in parents and trashed = false",
      spaces: 'drive',
      $fields: 'files(id)',
    );
    final existing = list.files?.firstOrNull?.id;
    if (existing != null) return _folderIds[''] = existing;

    final created = await api.files.create(
      drive.File(
        name: GDriveConfig.rootFolderName,
        mimeType: _folderMime,
        parents: ['root'],
      ),
      $fields: 'id',
    );
    log.info('Created ${GDriveConfig.rootFolderName} folder in Drive');
    return _folderIds[''] = created.id!;
  }

  Future<String> _ensureFolder(drive.DriveApi api, String dirPath) {
    if (dirPath == '/' || dirPath.isEmpty) return _rootId(api);
    final cached = _folderIds[dirPath];
    if (cached != null) return Future.value(cached);
    // Serialize creation of the same folder so we don't make duplicates.
    return _folderLocks[dirPath] ??= () async {
      try {
        final slash = dirPath.lastIndexOf('/');
        final parentPath = dirPath.substring(0, slash);
        final name = dirPath.substring(slash + 1);
        final parentId = await _ensureFolder(api, parentPath);

        final list = await api.files.list(
          q:
              "name = '${_q(name)}' and mimeType = '$_folderMime' and "
              "'$parentId' in parents and trashed = false",
          spaces: 'drive',
          $fields: 'files(id)',
        );
        final id =
            list.files?.firstOrNull?.id ??
            (await api.files.create(
              drive.File(name: name, mimeType: _folderMime, parents: [parentId]),
              $fields: 'id',
            )).id!;
        return _folderIds[dirPath] = id;
      } finally {
        _folderLocks.remove(dirPath);
      }
    }();
  }

  /// Lists every file under NoteVault. Returns an empty map when the
  /// folder doesn't exist yet. Throws on network/auth errors.
  Future<Map<String, DriveRemoteFile>> listAll() => _withApi((api) async {
    final rootId = await _rootId(api);

    // With the drive.file scope, Drive only returns files this app made,
    // so listing everything is cheap and stays inside our own data.
    final all = <drive.File>[];
    String? pageToken;
    do {
      final page = await api.files.list(
        q: 'trashed = false',
        spaces: 'drive',
        pageSize: 1000,
        pageToken: pageToken,
        $fields: 'nextPageToken,files($_fileFields)',
      );
      all.addAll(page.files ?? const []);
      pageToken = page.nextPageToken;
    } while (pageToken != null);

    final byId = {for (final f in all) f.id!: f};
    final pathCache = <String, String?>{rootId: ''};
    String? pathOf(String id, [int depth = 0]) {
      if (pathCache.containsKey(id)) return pathCache[id];
      final f = byId[id];
      final parent = f?.parents?.firstOrNull;
      if (f == null || parent == null || depth > 64) return pathCache[id] = null;
      final parentPath = pathOf(parent, depth + 1);
      return pathCache[id] = parentPath == null
          ? null
          : '$parentPath/${f.name}';
    }

    final files = <String, DriveRemoteFile>{};
    for (final f in all) {
      final path = pathOf(f.id!);
      if (path == null) continue; // outside NoteVault
      if (f.mimeType == _folderMime) {
        _folderIds.putIfAbsent(path, () => f.id!);
        continue;
      }
      final remote = DriveRemoteFile(
        id: f.id!,
        path: path,
        size: int.tryParse(f.size ?? '') ?? 0,
        lastModified: f.modifiedTime,
      );
      // If two devices raced and made duplicates, keep the newest.
      final existing = files[path];
      if (existing == null ||
          (remote.lastModified?.isAfter(
                existing.lastModified ?? DateTime(0),
              ) ??
              false)) {
        files[path] = remote;
      }
    }

    remoteFiles
      ..clear()
      ..addAll(files);
    return files;
  });

  Future<Uint8List> download(DriveRemoteFile file) => _withApi((api) async {
    final media =
        await api.files.get(
              file.id,
              downloadOptions: drive.DownloadOptions.fullMedia,
            )
            as drive.Media;
    final builder = BytesBuilder(copy: false);
    await for (final chunk in media.stream) {
      builder.add(chunk);
    }
    return builder.takeBytes();
  });

  /// Creates or overwrites the file at [path]. Empty [bytes] marks
  /// the file as deleted on other devices.
  Future<DriveRemoteFile> upload(
    String path,
    Uint8List bytes, {
    required DateTime lastModified,
  }) => _withApi((api) async {
    final slash = path.lastIndexOf('/');
    final dirPath = path.substring(0, slash);
    final name = path.substring(slash + 1);
    final parentId = await _ensureFolder(api, dirPath);

    var existingId = remoteFiles[path]?.id;
    if (existingId == null) {
      // We may not have listed yet: look it up so we don't make a duplicate.
      final list = await api.files.list(
        q:
            "name = '${_q(name)}' and '$parentId' in parents and "
            "mimeType != '$_folderMime' and trashed = false",
        spaces: 'drive',
        $fields: 'files(id)',
      );
      existingId = list.files?.firstOrNull?.id;
    }

    final media = drive.Media(
      Stream.value(bytes),
      bytes.length,
      contentType: mimeTypeFor(name),
    );
    final modified = lastModified.toUtc();
    final drive.File result;
    if (existingId != null) {
      result = await api.files.update(
        drive.File(modifiedTime: modified),
        existingId,
        uploadMedia: media,
        $fields: _fileFields,
      );
    } else {
      result = await api.files.create(
        drive.File(name: name, parents: [parentId], modifiedTime: modified),
        uploadMedia: media,
        $fields: _fileFields,
      );
    }

    final remote = DriveRemoteFile(
      id: result.id!,
      path: path,
      size: int.tryParse(result.size ?? '') ?? bytes.length,
      lastModified: result.modifiedTime ?? modified,
    );
    remoteFiles[path] = remote;
    return remote;
  });

  /// Basic info about the signed-in user's Drive storage.
  Future<(int used, int? limit)> storageQuota() => _withApi((api) async {
    final about = await api.about.get($fields: 'storageQuota');
    final q = about.storageQuota;
    return (
      int.tryParse(q?.usage ?? '') ?? 0,
      int.tryParse(q?.limit ?? ''),
    );
  });

  static String mimeTypeFor(String name) {
    final lower = name.toLowerCase();
    if (lower.endsWith('.md')) return 'text/markdown';
    if (lower.endsWith('.pdf')) return 'application/pdf';
    if (lower.endsWith('.png') || lower.endsWith('.p')) return 'image/png';
    if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) return 'image/jpeg';
    if (lower.endsWith('.json')) return 'application/json';
    return 'application/octet-stream';
  }
}

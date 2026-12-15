import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/gdrive/drive_store.dart';
import 'package:saber/data/gdrive/gdrive_auth.dart';
import 'package:saber/data/gdrive/gdrive_config.dart';
import 'package:saber/data/nextcloud/readable_bytes.dart';
import 'package:saber/data/nextcloud/saber_syncer.dart';
import 'package:saber/data/prefs.dart';

/// Settings card for the Google Drive account used for sync.
class GoogleDriveProfile extends HookWidget {
  const GoogleDriveProfile({super.key});

  @override
  Widget build(BuildContext context) {
    final email = useValueListenable(stows.gdriveEmail);
    final name = useValueListenable(stows.gdriveName);
    final busy = useState(false);
    final quota = useState<(int, int?)?>(null);
    final colorScheme = ColorScheme.of(context);

    useEffect(() {
      quota.value = null;
      if (email.isEmpty) return null;
      var cancelled = false;
      DriveStore.instance
          .storageQuota()
          .then((q) {
            if (!cancelled) quota.value = q;
          })
          .catchError((_) {});
      return () => cancelled = true;
    }, [email]);

    void showMessage(String message) {
      ScaffoldMessenger.maybeOf(
        context,
      )?.showSnackBar(SnackBar(content: Text(message)));
    }

    Future<void> signIn() async {
      if (!GDriveAuth.isSupported) {
        return showMessage('Google Drive sync works on Android, iOS and macOS.');
      }
      if (!GDriveAuth.isConfigured) {
        return showMessage(
          'Google Drive is not configured in this build yet '
          '(see docs/GOOGLE_DRIVE_SETUP.md).',
        );
      }
      busy.value = true;
      try {
        final signedIn = await GDriveAuth.signIn();
        showMessage('Syncing with $signedIn');
      } catch (e) {
        GDriveAuth.log.warning('Sign in failed: $e', e);
        showMessage('Sign in failed: $e');
      } finally {
        busy.value = false;
      }
    }

    Future<void> signOut() async {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Sign out of Google Drive?'),
          content: const Text(
            'Your notes stay on this device and in Drive. '
            'They just stop syncing until you sign in again.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Sign out'),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
      await GDriveAuth.signOut();
      SaberSyncInterface.reset();
    }

    Future<void> resyncEverything() async {
      stows.fileSyncResyncEverythingDate.value = DateTime.now();
      final allFiles = await FileManager.getAllFiles(
        includeExtensions: true,
        includeAssets: true,
      );
      for (final file in allFiles) {
        syncer.uploader.enqueueRel(file);
      }
      showMessage('Uploading ${allFiles.length} files to Drive');
    }

    final signedIn = email.isNotEmpty;
    final q = quota.value;

    return ListTile(
      visualDensity: VisualDensity.standard,
      onTap: busy.value ? null : (signedIn ? null : signIn),
      leading: CircleAvatar(
        radius: 24,
        backgroundColor: colorScheme.primaryContainer,
        child: Icon(
          signedIn ? Icons.cloud_done : Icons.add_to_drive,
          color: colorScheme.onPrimaryContainer,
        ),
      ),
      title: Text(
        signedIn
            ? (name.isNotEmpty ? 'Hi, $name' : 'Google Drive')
            : 'Sync with Google Drive',
      ),
      subtitle: Text(
        signedIn
            ? '$email\nSyncing to My Drive/${GDriveConfig.rootFolderName}'
                  '${q == null ? '' : ' · ${readableBytes(q.$1)}'
                            '${q.$2 == null ? '' : ' of ${readableBytes(q.$2!)}'} used'}'
            : busy.value
            ? 'Signing in…'
            : 'Tap to sign in. Notes work offline and sync when online.',
      ),
      isThreeLine: signedIn,
      trailing: busy.value
          ? const SizedBox.square(
              dimension: 24,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : signedIn
          ? Row(
              mainAxisSize: .min,
              children: [
                IconButton(
                  icon: const Icon(Icons.cloud_upload),
                  tooltip: 'Upload everything again',
                  onPressed: resyncEverything,
                ),
                IconButton(
                  icon: const Icon(Icons.logout),
                  tooltip: 'Sign out',
                  onPressed: signOut,
                ),
              ],
            )
          : null,
    );
  }
}

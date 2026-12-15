/// OAuth client IDs for Google Drive sync.
///
/// These are not secrets: OAuth client IDs ship inside every app binary.
/// They can be overridden at build time with
/// `--dart-define=GDRIVE_SERVER_CLIENT_ID=...` and
/// `--dart-define=GDRIVE_APPLE_CLIENT_ID=...`.
///
/// See docs/GOOGLE_DRIVE_SETUP.md for how to create them.
abstract final class GDriveConfig {
  /// The "Web application" OAuth client ID.
  /// Required on Android (used by Credential Manager).
  static const serverClientId = String.fromEnvironment(
    'GDRIVE_SERVER_CLIENT_ID',
    defaultValue: _serverClientId,
  );

  /// The "iOS" OAuth client ID (also used for macOS).
  static const appleClientId = String.fromEnvironment(
    'GDRIVE_APPLE_CLIENT_ID',
    defaultValue: _appleClientId,
  );

  static const _serverClientId =
      '861173405736-29qk5op3uu1flqkq54da7qrc37bn4r6f.apps.googleusercontent.com';
  static const _appleClientId =
      '861173405736-pclvdqn1af2g3ini2o377lo7vc3d536a.apps.googleusercontent.com';

  /// The folder in the user's Drive that holds all synced notes.
  static const rootFolderName = 'NoteVault';
}

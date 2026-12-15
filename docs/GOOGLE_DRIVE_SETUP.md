# Google Drive setup (one time, ~10 minutes)

NoteVault talks to Google Drive directly. There's no server to run. Google only needs to know the app exists, which means creating a few **OAuth client IDs**. They aren't secrets: they ship inside the app.

Go to <https://console.cloud.google.com> and sign in with the Google account whose Drive you want to use.

## 1. Project and API
1. Create a project called **NoteVault**.
2. Open **APIs & Services → Library**, search for **Google Drive API**, and click **Enable**.

## 2. Consent screen (Google Auth Platform)
1. **Branding**: set the app name to `NoteVault` and the support email to your own address.
2. **Audience**: choose **External**, add yourself as a test user, then click **Publish app**.
   Publishing matters. In "Testing" mode Google signs you out every 7 days.
   NoteVault only asks for the `drive.file` scope (it can only see the files it creates), so publishing doesn't need Google's review.
3. **Data access**: add the scope `https://www.googleapis.com/auth/drive.file`.

## 3. Clients (Google Auth Platform → Clients → Create client)
| Type | Fields |
|---|---|
| **Web application** | Name: `NoteVault server`. Nothing else. → copy the **Client ID**: this is `GDRIVE_SERVER_CLIENT_ID` |
| **Android** | Package: `com.pouyashahrdami.notevault`, SHA-1: `4D:70:48:63:1F:94:62:C4:64:75:7F:27:15:D5:18:BC:D9:DA:1C:04` |
| **iOS** | Bundle ID: `com.pouyashahrdami.notevault` → copy the **Client ID**: this is `GDRIVE_APPLE_CLIENT_ID` (also used on macOS) |

The SHA-1 comes from the private signing key at `~/.android-keys/notevault.jks` (its password is in `android/key.properties`, which is git-ignored). **Back this key up.** Without it, future builds can't update the installed app or keep the Google sign-in working.

## 4. Put the two IDs in the app
Paste the two client IDs into `lib/data/gdrive/gdrive_config.dart` (`_serverClientId` and `_appleClientId`). Then run `scripts/gdrive_apple_url_scheme.sh`, which adds the reversed iOS client ID as a URL scheme for iOS and macOS.

## What ends up in Drive
```
My Drive/NoteVault/
  Books/Clean Code.sbn2        ← handwritten note (binary)
  Books/Clean Code.sbn2.p      ← preview image
  Books/Clean Code.sbn2.0      ← attached PDF / image assets
  Coding/Dart notes.md         ← Markdown note, readable by anything
```

## Current setup (done 2026-12-15)

- Google Cloud project: **NoteVault** (`notevault-517821`), Drive API enabled.
- Google Auth Platform: External, **In production**, scope `drive.file` only (non-sensitive, no verification needed).
- Home page / privacy / terms: https://pouyashahrdami.github.io/notevault/ (served from the `gh-pages` branch).
- Web client ID (used as `serverClientId`) is in `lib/data/gdrive/gdrive_config.dart`.
- Android client: package `com.pouyashahrdami.notevault`, SHA-1 of `~/.android-keys/notevault.jks`.
- iOS client (also used on macOS): "NoteVault iOS and macOS", bundle `com.pouyashahrdami.notevault`, team `ZH8T78AUN7`. Its ID is in `gdrive_config.dart` and the Info.plists.

# NoteVault

My own notes app for handwriting, PDFs and typed notes, across a Galaxy Tab, a Mac and an iPhone. It replaces GoodNotes and Samsung Notes for me.

> **Based on [Saber](https://github.com/saber-notes/saber)** by Adil Hanney and its contributors, licensed under GPL-3.0. NoteVault is a separate fork with its own features; it isn't affiliated with or endorsed by the Saber project. Saber's original README is kept in [README-saber.md](README-saber.md).

## What NoteVault adds

- **Google Drive sync** that works offline. Everything lives in `My Drive/NoteVault`, keeping your folders. It only asks for the `drive.file` scope, so it sees only the files it creates. Setup: [docs/GOOGLE_DRIVE_SETUP.md](docs/GOOGLE_DRIVE_SETUP.md).
- **Bulk PDF import** that keeps sub-folders, with a progress dialog.
- **Read mode for PDFs:** they open scroll-only (finger or pen), and a Write button switches to annotating.
- **Notes next to a PDF page:** extra writing room to the right of any page.
- **Infinite canvas:** one sheet that grows in every direction. The whiteboard uses it too.
- **Pen feel settings:** stabilization, smoothing, pressure sensitivity, pressure curve, tapered ends, and presets (fine liner, fountain, brush, sketch).
- **Home dashboard:** quick actions, "pick up where you left off", folders.
- Paper styles, PDF page thumbnails and search, and typed notes saved as Markdown (`.md`).

## Build

Flutter 3.50+. App ID `com.pouyashahrdami.notevault`.

```bash
flutter build apk --release      # Android
flutter build macos --release    # macOS
flutter build ios --release      # iOS
```

## License

GPL-3.0, the same as Saber. See [LICENSE.md](LICENSE.md).

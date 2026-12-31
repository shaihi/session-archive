# Changelog

Versions follow [semantic versioning](https://semver.org).

## 1.3.0 - 2026-12-31

- The app can update itself. **Check for Updates…** and **Update Automatically** are in the Session Archive menu, and an update waits for running moves.
- Quitting during a move stops it cleanly first.
- To get this version, download it once by hand or with `brew upgrade`. The command line tool still updates with `brew upgrade`.
- Moves show a percentage. OneDrive doesn't report how far an upload is, so there you see that it is busy.
- Fixed: a OneDrive upload that took longer than about 30 seconds could stop with "it took too long to respond". Nothing was lost when it did.
- A slow transfer is no longer stopped after an hour while it is still getting further. Uploads to OneDrive, which can't be followed, still stop after an hour.
- The About window shows who made the app.

## 1.2.0 - 2026-12-31

- Homebrew now installs the app and the `session-archive` command separately, so you can have either or both.
- If you installed with Homebrew before, `brew upgrade` keeps only the command. Get the app back with `brew install --cask shaihi/session-archive/session-archive`.

## 1.1.0 - 2026-12-31

- New `session-archive` command: list, archive and restore conversations from the terminal.
- The app updates its list when you return to it.
- The app and the command can't move the same conversation at the same time.
- Fixed: a move could occasionally stop with "The file couldn't be saved". Nothing was lost when it did.

## 1.0.2 - 2026-12-31

- The app opens for every user of the Mac, not only the one who installed it.

## 1.0.1 - 2026-12-31

- A new logo.
- Homebrew installs the ready-made app, so Xcode is no longer needed.

## 1.0.0 - 2026-12-31

- First release: see every Claude Code conversation on your Mac, move it to iCloud Drive or OneDrive to free space, and bring it back when you need it.

<p align="center"><img src="docs/icon.png" width="128" alt=""></p>
<h1 align="center">Session Archive</h1>
<p align="center">Free up space on your Mac by moving old Claude Code conversations to iCloud Drive or OneDrive. One click moves them, one click brings them back.</p>
<p align="center">
  <a href="https://github.com/shaihi/session-archive/releases/latest"><img src="https://img.shields.io/badge/release-v1.3.0-blue" alt="Latest release: 1.3.0"></a>
  <a href="https://github.com/shaihi/session-archive/actions/workflows/ci.yml"><img src="https://github.com/shaihi/session-archive/actions/workflows/ci.yml/badge.svg" alt="Tests"></a>
  <img src="https://img.shields.io/badge/macOS-15%2B-blue" alt="macOS 15 or later">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-green" alt="MIT license"></a>
</p>

![The main window: four conversations with their size and place, two on this Mac and two in the cloud](docs/screenshot.png)

- **See everything:** what each conversation is about, its size, session ID and location.
- **Choose where it goes:** any folder in iCloud Drive or OneDrive.
- **Safe:** the copy on your Mac is removed only after the saved one is checked and uploaded.
- **Picks up where you left off:** after **Bring Back**, `claude --resume` works as before.

> [!WARNING]
> **Use at your own risk.** This app moves and deletes files on your Mac. It checks every copy first, but comes without any warranty. Try it with one small conversation, and keep a backup of anything you can't lose.

## Install

You need macOS 15 or later.

### The app

With Homebrew:

```sh
brew tap shaihi/session-archive https://github.com/shaihi/session-archive
brew install --cask shaihi/session-archive/session-archive
```

Or open the DMG from the [latest release](https://github.com/shaihi/session-archive/releases/latest) and drag **Session Archive** to Applications.

The app is not notarized by Apple, so the first time go to **System Settings > Privacy & Security** and choose **Open Anyway**.

The app can keep itself up to date: turn on **Update Automatically** in the Session Archive menu. It contacts GitHub only to look for new versions.

### The command line tool

It works with or without the app:

```sh
brew tap shaihi/session-archive https://github.com/shaihi/session-archive
brew install --formula shaihi/session-archive/session-archive
```

Without Homebrew, use the copy inside the app: `sudo mkdir -p /usr/local/bin && sudo ln -s "/Applications/Session Archive.app/Contents/Helpers/session-archive" /usr/local/bin/`

```sh
session-archive folder ~/Library/Mobile\ Documents/com~apple~CloudDocs/Archive   # where archives go
session-archive list                 # --mac, --cloud, --search, --sort, --json
session-archive archive 3f2a91c0     # move to the cloud
session-archive restore 3f2a91c0     # bring back
```

If you have both, they share the same folder and list.

## Good to know

- Conversations can contain private files and passwords. They are compressed, not encrypted, so anyone with access to your cloud account can read them.
- Saved copies are never deleted by the app, also after you bring a conversation back.
- Without the app: `zstd -dc FILE.tar.zst | tar -x -C ~/.claude/projects/PROJECT-FOLDER`

## Develop

`swift test` runs the tests and `scripts/install.sh` builds and installs the app. Changes are in the [changelog](CHANGELOG.md).

Made by [Shai Haim](https://github.com/shaihi). Not affiliated with Anthropic, Apple or Microsoft. [MIT license](LICENSE).

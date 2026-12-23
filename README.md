# Refe

Refe is a native macOS app for collecting design references. Keep the original images, remember what you liked about them, and export a selection with notes for your design workflow.

Refe has a Spanish interface and runs on macOS 14 or later, on both Apple Silicon and Intel. It uses SwiftUI, AppKit, ImageIO and Sparkle. No backend, analytics or AI account is required.

## Install and update

The [latest release](https://github.com/jsred/refe/releases/latest) includes a universal ZIP. Copy the extracted Refe app to Applications. The app uses local code signing and is not notarized by Apple. If macOS blocks the download, build from source using the instructions below.

In the packaged app, choose **Refe → Buscar actualizaciones…**. This checks GitHub Releases on demand. Review the release notes and confirm installation to update and relaunch. Refe does not schedule update checks or automatic downloads. Your library lives outside the app.

Builds from before the update menu was introduced need one manual replacement. After that the menu handles updates.

## Build and run

With a current Swift toolchain and a macOS SDK installed, run these commands from the repository root.

```sh
./scripts/swift.sh test
./scripts/build.sh
open dist/Refe.app
```

The build script downloads the pinned Sparkle SDK, verifies the SHA-256 checksum, and packages a universal app. A bare SwiftPM build omits the updater and does not require Sparkle. The Swift wrapper supports standalone Command Line Tools that need the macOS 26.5 SDK and the bundled Swift Testing plugins.

## First library

1. Choose **Crear en iCloud Drive** when available, or select a parent folder outside your source checkout with the folder picker. Refe creates a new folder named **Refe Library**. Use iCloud Drive if you want to access it from another Mac.
2. Import images from Finder or paste an image with **⇧⌘V**. Refe copies the originals and skips identical files.
3. Select a reference and choose **Editar detalles**. Add comma-separated tags, the source URL, and a note about the design decision you want to remember.
4. Search across titles, tags, notes, and sources. Use a project tag to group references. Press **Space** or double-click for a larger preview.
5. Export the current filtered results with **⇧⌘E**. Check the count in the dialog. The new folder contains copies of the original files and a Markdown brief with relative links. Review notes, sources and embedded image metadata before sharing. Refe does not send anything to a model.

| Shortcut | Action |
| --- | --- |
| ⇧⌘N | Create library |
| ⌘O | Open library |
| ⌘I | Import images |
| ⇧⌘V | Import from clipboard |
| ⌘R | Refresh library |
| ⇧⌘E | Export filtered references |

## Storage and sync

The library contains original files under `Images/` and one JSON record per image under `Metadata/`. SHA-256 content digests identify exact duplicates. The index lives in memory. The gallery decodes thumbnails on demand at the display size, up to 512 pixels per side. It releases offscreen images and uses an 8 MiB cache budget, cleared on deactivation. Visible images, previews and the index are separate from that budget. Moving an image to Refe’s trash is reversible and does not free disk space.

On another Mac, wait for iCloud Drive to sync, then use **Abrir biblioteca** to open the same folder. Refe listens for file changes with FSEvents and batches updates. Changes received while the app is inactive are processed on return. Use **⌘R** to force a fresh scan. Download originals in Finder for offline access. Keep a separate backup.

Refe checks for stale edits on disk before writing. Simultaneous offline edits on different Macs are not automatically merged. Wait for sync before editing the same reference elsewhere. This early build focuses on still images and small personal libraries.


## Publishing updates

The release maintainer uses the dedicated Sparkle account `jsred.refe` in the macOS Keychain. Only its public key is included in the app. Keep the private key in the Keychain and retain a secure backup for future releases.

1. Increase both `CFBundleShortVersionString` and `CFBundleVersion` in `Resources/Info.plist`. Add notes in `releases/<version>.md`.
2. Run `./scripts/release.sh sign` to test, build, sign and verify locally. Use `prepare` to build just the ZIP without the release key.
3. Commit and push to `main`. Run `./scripts/release.sh publish` to rebuild, verify, and publish the ZIP and signed appcast together on GitHub Releases.

Refe verifies the signed appcast, checks the bundle identifier and verifies the update archive before extraction. Forks distributing their own updates must set their own feed, release repository, key and bundle identifier.

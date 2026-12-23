# Refe

Refe is a native macOS app for collecting design references. Keep the original images, remember what you liked about them, and export a selection with notes for your design workflow.

The first build has a Spanish interface. It runs on macOS 14 or later and uses SwiftUI, AppKit, and ImageIO. No external dependencies, backend, analytics, or AI account are required.

## Build and run

With a current Swift toolchain and a macOS SDK installed, run these commands from the repository root.

```sh
./scripts/swift.sh test
./scripts/build.sh
open dist/Refe.app
```

The script builds for the current Mac and signs the app locally. This is a development build without notarization. The Swift wrapper supports standalone Command Line Tools that need the macOS 26.5 SDK and the bundled Swift Testing plugins.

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

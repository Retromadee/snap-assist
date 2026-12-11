# Snap Assist

A tiny macOS menu bar app that brings Windows' **Snap Assist** to the Mac. Snap a window to a half of the screen and the free half shows a grid of your other open windows; one click and the chosen window fills that space.

Works with any snapping method: **Rectangle**, Magnet, keyboard shortcuts, dragging to the edge, or macOS native tiling.

**[Download for macOS](https://github.com/Retromadee/snap-assist/releases/latest)** · macOS 15+ · Apple Silicon and Intel

English | [Italiano](README.it.md)

![Snap Assist picker](docs/screenshot.png)

## Requirements

- macOS 15 or later

## Install

### Download the DMG

1. Download `SnapAssist-<version>.dmg` from the [latest release](https://github.com/Retromadee/snap-assist/releases/latest).
2. Open it and drag **SnapAssist.app** onto **Applications**.
3. Open Snap Assist. Because the app is not notarized by Apple, macOS blocks the first launch: open **System Settings → Privacy & Security**, scroll down and click **Open Anyway** next to the Snap Assist message, then confirm.

### Homebrew

```sh
brew trust retromadee/tap
brew install --cask retromadee/tap/snap-assist
```

(`brew trust` is only needed once; recent Homebrew versions ask you to trust third-party taps before installing from them.)

Homebrew skips the "Open Anyway" step. Upgrade with `brew upgrade --cask snap-assist`; remove with `brew uninstall --cask snap-assist` (add `--zap` to also delete preferences).

### Updates

Snap Assist checks for a new version at launch and once a day. When one is out, it shows what's new and offers **Install and Relaunch**: it downloads the update, checks it's signed with the same certificate as your copy, swaps it in and reopens. Accessibility and Screen Recording permissions carry over. You can also click **Check for Updates…** in the menu. The check only asks GitHub for the latest release number; nothing about you is sent.

## Build from source

From the repository folder, run `./scripts/build-app.sh release`. This creates `dist/SnapAssist.app` and a drag-to-Applications installer at `dist/SnapAssist.dmg`. Open the DMG and drag **SnapAssist.app** onto the **Applications** shortcut inside.

To also copy the app into `~/Applications`, run `./scripts/build-app.sh release install`.

## Publishing a release (maintainers)

1. Once per machine, run `./scripts/setup-signing.sh`. Releases signed with this stable identity keep users' Accessibility and Screen Recording permissions across upgrades; ad-hoc signed releases make users grant them again after every upgrade.
2. Run `./scripts/release.sh 1.3.5` (the new version number). It bumps `Info.plist`, builds a universal (Apple Silicon + Intel) app, and writes `dist/SnapAssist-1.3.5.zip`, `dist/SnapAssist-1.3.5.dmg` and the cask at `packaging/homebrew/Casks/snap-assist.rb` with the right `sha256`.
3. Commit the version bump, then run `./scripts/release.sh --publish`. Installed copies find the new release within a day and offer to install it; the release notes become the "what's new" text. Keep the zip named `SnapAssist-<version>.zip` and sign with the same identity, or the in-app update refuses it. It creates the GitHub release `v1.3.5` with the zip and DMG and pushes the cask to the `Retromadee/homebrew-tap` repository, creating it if needed.

The app is not notarized by Apple, so the cask removes the download quarantine flag after install. A Developer ID certificate and notarization would be needed to submit to the main Homebrew cask repository.

## Language

The UI follows the macOS language: **English** by default, **Italian** when the system is in Italian. Nothing to configure.

To force a language for Snap Assist only: System Settings → General → Language & Region → Apps → Snap Assist.

## Permissions

On first launch the app opens a **Permissions** panel with the status of both permissions and buttons that jump straight to the right System Settings pane. While the panel is open the app also appears in the Dock and ⌘Tab; closing it returns the app to menu-bar-only mode.

| Permission | Why | Where |
|---|---|---|
| **Accessibility** | read the position/size of the frontmost window and move the chosen one | System Settings → Privacy & Security → Accessibility |
| **Screen Recording** | capture window thumbnails for the picker | System Settings → Privacy & Security → Screen Recording |

Without Accessibility the app cannot work. Without Screen Recording it still works, but shows app icons instead of previews. After granting Screen Recording you may need to restart the app (**Restart Snap Assist** in the panel or the menu).

> If permissions look "forgotten" after a rebuild, make sure you created the stable signing identity with `./scripts/setup-signing.sh`: with an ad-hoc signature the permission must be granted again on every build.

## Usage

**Drag to an edge to snap** (like Windows): drag a window by its title bar toward the left or right edge of the screen and a preview appears as soon as the pointer gets close, with no need to push or wait. Release to snap. Corners give quarters, the top edge fills the screen, and dragging a snapped window away restores its previous size. Edges shared with another monitor are ignored so you can still move windows between screens. Turn it off in **Settings → Snap windows by dragging them to a screen edge**.

> Tip: turn off macOS's own **System Settings → Desktop & Dock → Drag windows to screen edges to tile** so the two previews don't overlap.

1. Snap a window to the left (or right) half with Rectangle or by dragging it to the edge.
2. With the default **Windows 10 Snap Assist** mode, the free half dims and shows your other windows when that space is available.
3. Click a window to place beside the snapped one: it is moved, resized and brought to the front.
4. `Esc` or a click outside the panel cancels.

Windows are ordered by recent app activation, with each app's windows kept in their current front-to-back order. The app's own windows and the window that was just snapped are excluded. Other windows from the same app remain eligible. The panel appears only after a window is **newly** snapped; simply clicking an already snapped window does not reopen it.

In **Settings → Behavior → After snapping**, choose how the companion window is selected:

- **Windows 10 Snap Assist** (default): show the picker when the complementary half is free; do not interrupt you if it is occupied. For quarter snaps, show the picker in the first free adjacent quarter.
- **Ask me**: show the picker after every new half or quarter snap, including when its destination is occupied.
- **Automatically pair**: move the most recently active eligible window into a free destination without showing the picker. If the destination is occupied or there is no eligible window, do nothing.

Automatic pairing prefers the most recently activated app and then its frontmost eligible visible window. The activation history starts when Snap Assist launches; before it has history, visible front-to-back window order is used. Spaces that are not visible are not candidates.

**Center with Control**: double-tap **Control** (or triple-tap, configured in Settings → Behavior) to center the focused window on its screen. Control used as a modifier (Ctrl+C, Ctrl+click, Ctrl+scroll) does not trigger it.

To launch at login: System Settings → General → Login Items → “+” and choose `SnapAssist.app`.

### Divider between the two windows

When two windows occupy two adjacent areas of the same screen — halves, quarters or a grid — a divider sits on the boundary and lets you resize both at once. It is vertical between side-by-side windows and horizontal between stacked ones.

- The bar **only appears when the pointer is right on the boundary** (within about 8 points), so it does not pop up while you use a sidebar or pass nearby. It does not float above other apps or cover the rest of the screen.
- Hovering it shows a small handle with three dots that follows the pointer; you can grab the bar **anywhere along its length**, not only on the handle. The cursor becomes horizontal or vertical and dragging resizes both windows while keeping their outer edges (120 points minimum each).
- It stays after you move the split (e.g. 60/40), as long as the two windows remain adjacent.
- Each screen has its own bar when there are adjacent pairs on both.
- It hides when the picker opens, when the windows are no longer adjacent, or when another window covers the boundary.
- It can be disabled from the menu: **Resize divider between side-by-side windows**.

### Layouts (Shift + drag)

In **Settings → Layouts** choose a preset — halves, thirds, **center + sides**, rows, 2×2, main + stack, stack + main, 3×2, 2×3 — or build your own on the canvas: drag on an empty area to draw a zone, drag inside a zone to move it, drag its edges to resize it, and use **Delete** to remove it. **Generate grid** gives you a starting point.

![Layout editor](docs/layout-editor.png)

Then hold **Shift** and drag a window by its title bar. The zones appear in an overlay; move over a zone and release to place the window there. The overlay is per screen, ignores mouse events, and the drag keeps working normally.

**Launch at login** is available in the same Settings window under Behavior (macOS may ask you to approve it in System Settings → General → Login Items).

## Known limitations

- Windows of apps that refuse programmatic resizing (some System Settings panes, some panels) are not moved: the app plays a beep.
- Windows on other Spaces are not offered (only visible windows are).
- With Stage Manager enabled frames are offset and detection may not fire.
- Not signed/notarized for distribution: this is a personal project, not a Mac App Store app.

## Uninstall

1. Quit Snap Assist (menu → Quit).
2. Delete `SnapAssist.app`.
3. Optionally remove its entry from Accessibility and Screen Recording in System Settings.

Preferences stay in `~/Library/Preferences/com.retromadee.snapassist.plist`.

## License

MIT — see [LICENSE](LICENSE).

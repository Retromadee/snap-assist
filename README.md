# Snap Assist

Windows-style window snapping for the Mac. Snap a window to one half of the screen, then pick which window fills the other half.

English | [Italiano](README.it.md)

![Snap Assist](docs/screenshot.png)

## What it does

- **Drag a window to the edge** of the screen to snap it: left or right for halves, a corner for quarters, the top to fill the screen.
- After you snap one window, it **shows your other windows** in the free half. Click one and it fills that space.
- **Drag the line between two windows** to resize both at once.
- **Hold Shift while dragging** a window to drop it into a layout, like thirds or a 2×2 grid. You can make your own layouts.
- **Double-tap Control** to center the window you're using.
- Works alongside Rectangle, Magnet, keyboard shortcuts and macOS's own tiling.

## Install

1. Download the **.dmg** file from the [latest release](https://github.com/Retromadee/snap-assist/releases/latest).
2. Open it and drag **SnapAssist** into **Applications**.
3. Open it. The first time, macOS blocks it because it isn't from the App Store. Go to **System Settings › Privacy & Security**, scroll down and click **Open Anyway**.

Or with Homebrew:

```sh
brew trust retromadee/tap
brew install --cask retromadee/tap/snap-assist
```

Needs macOS 15 or later.

## Permissions

The first time you open it, Snap Assist shows a small window with two buttons:

- **Accessibility** (needed): lets it move and resize your windows.
- **Screen Recording** (optional): lets it show previews of your windows. Without it you see app icons instead.

## Settings

Click the Snap Assist icon in the menu bar › **Settings…** to:

- choose what happens after you snap a window (show the picker, always ask, or pick a window for you),
- turn edge snapping, previews or the resize line on or off,
- edit your Shift-drag layouts,
- turn on **Launch at login**.

Tip: also using macOS's own tiling? Turn off **System Settings › Desktop & Dock › Drag windows to screen edges to tile**, so the two don't overlap.

## Updates

Updates come inside the app: when there's a new version, it asks and installs it for you. Your permissions stay.

## Uninstall

Click the icon › **Quit Snap Assist**, then move **SnapAssist** to the Trash.

---

Based on [Francesco Racano's Snap Assist](https://github.com/hellomoto8999/snap-assist). Free and open source (MIT). Developers: see [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md).

# Wallflow

A macOS menu-bar app that gives **every desktop on every screen its own wallpaper**, fetched automatically from [Wallhaven](https://wallhaven.cc).

- Different image per display *and* per desktop (Space) — including desktops that aren't on screen
- New wallpapers every 1/3/6/12/24 hours, or **Next Wallpaper** (⌘N) any time
- Pick categories: General, Anime, People (any combination)
- SFW only, this month's toplist, sized to each screen (no blurry upscales)
- New desktops and newly connected screens get their own image within seconds
- Images saved to `~/Pictures/Wallpapers`, newest 200 kept (your own files there are never touched)
- Launch at login
- **Live wallpapers** per desktop: your own videos, free Pexels videos, or a slow pan/zoom over a still — muted, and paused whenever nobody can see them

## Install

1. Download **Wallflow-x.y.z.zip** from the [latest release](https://github.com/hartejsingh99-cloud/Wallflow/releases/latest) and unzip it.
2. Drag **Wallflow.app** into **Applications**.
3. First launch only — Wallflow isn't notarized by Apple (that needs a paid developer account), so macOS blocks it once:
   - Open it, click **Done** on the warning, then go to **System Settings → Privacy & Security**, scroll down and click **Open Anyway** next to "Wallflow was blocked". Or run in Terminal:
     ```bash
     xattr -dr com.apple.quarantine /Applications/Wallflow.app
     ```
4. A photo icon appears in the menu bar. Wallflow fills every desktop right away.

Works on macOS 14 or later, Apple silicon and Intel. Per-desktop wallpapers rely on private macOS functions — tested on macOS 27.

## Get a Pexels API key (optional, for video wallpapers)

Your own videos and the pan/zoom mode need no key. For free stock videos:

1. Go to [pexels.com/api](https://www.pexels.com/api/) and sign up for a free Pexels account (or log in).
2. Request an API key on that page — describe it as a personal wallpaper app; any website field can be this repo's URL. The key appears instantly.
3. Copy it, then in the Wallflow menu choose **Add Pexels API Key…**, paste, and **Save**. It's stored in your Keychain.

Free keys allow 200 requests/hour and 20,000/month — Wallflow uses one search per rotation, so you won't come close. Clear the field to stop using Pexels.

## Build from source

Requires macOS 14+ and Xcode / Swift 6.

```bash
./scripts/build-app.sh      # builds, ad-hoc signs, installs to ~/Applications/Wallflow.app
open ~/Applications/Wallflow.app
swift test                  # 35 unit tests
swift run wallflow-probe    # lists every display/desktop target the app sees
./scripts/release.sh 2.0.0  # universal (arm64 + x86_64) zip for a GitHub release
```

## How per-desktop wallpapers work

macOS has no public API for a desktop that isn't on screen. Wallflow loads three private functions at runtime (`CGSCopyManagedDisplaySpaces`, `DesktopPictureSetDisplayForSpace`, `DesktopPictureCopyDisplayForSpace`), writes each Space's picture directly, and reads it back to confirm. On macOS 27 the image path must be absolute (the wallpaper agent is sandboxed). If the functions are missing it falls back to `NSWorkspace.setDesktopImageURL`, which changes only the visible desktop of each screen.

macOS seeds a new desktop with the wallpaper of the one it was created from, so Wallflow treats a duplicated image as missing and gives the copy its own.

Approach learned from reading [WallpaperMachine](https://github.com/MMFoundation/WallpaperMachine); no code copied.

## Live wallpapers

Go to a desktop and choose **Live Wallpaper on This Desktop** in the menu. Wallflow picks, in order:

1. your own videos in `~/Movies/Wallflow` (`.mp4`, `.mov`, `.m4v`)
2. Pexels videos — add a free key from [pexels.com/api](https://www.pexels.com/api/) with **Add Pexels API Key…** (kept in your Keychain); downloads go to `~/Movies/Wallflow/Pexels`, newest 15 kept
3. a slow pan/zoom over a downloaded Wallhaven still (works with no setup)

A live wallpaper is muted and plays only while its desktop is on screen, not fully covered, not in Low Power Mode, and — with **Pause on Battery** (on by default) — not on battery. It never keeps the display awake. The desktop's real macOS wallpaper is set to a frame of the video, so Mission Control thumbnails match.

How: a borderless window at desktop level, pinned to one Space with the private `CGSAddWindowsToSpaces` / `CGSRemoveWindowsFromSpaces` (AppKit alone can only show a window on the current Space or on all of them). Check playback with `swift run wallflow-probe --live-test some.mp4`.

# Wallflow

A macOS menu-bar app that gives **every desktop on every screen its own wallpaper**, fetched automatically from [Wallhaven](https://wallhaven.cc).

- Different image per display *and* per desktop (Space) — including desktops that aren't on screen
- New wallpapers every 1/3/6/12/24 hours, or **Next Wallpaper** (⌘N) any time
- Pick categories: General, Anime, People (any combination)
- SFW only, this month's toplist, sized to each screen (no blurry upscales)
- New desktops and newly connected screens get their own image within seconds
- Images saved to `~/Pictures/Wallpapers`, newest 200 kept (your own files there are never touched)
- Launch at login

## Build

Requires macOS 14+ and Xcode / Swift 6.

```bash
./scripts/build-app.sh      # builds, ad-hoc signs, installs to ~/Applications/Wallflow.app
open ~/Applications/Wallflow.app
swift test                  # 24 unit tests
swift run wallflow-probe    # lists every display/desktop target the app sees
```

## How per-desktop wallpapers work

macOS has no public API for a desktop that isn't on screen. Wallflow loads three private functions at runtime (`CGSCopyManagedDisplaySpaces`, `DesktopPictureSetDisplayForSpace`, `DesktopPictureCopyDisplayForSpace`), writes each Space's picture directly, and reads it back to confirm. On macOS 27 the image path must be absolute (the wallpaper agent is sandboxed). If the functions are missing it falls back to `NSWorkspace.setDesktopImageURL`, which changes only the visible desktop of each screen.

macOS seeds a new desktop with the wallpaper of the one it was created from, so Wallflow treats a duplicated image as missing and gives the copy its own.

Approach learned from reading [WallpaperMachine](https://github.com/MMFoundation/WallpaperMachine); no code copied.

## Roadmap

- v2: live / video wallpapers (desktop-level window + AVPlayer, paused when covered or on battery)

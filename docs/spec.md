# Wallflow — spec (v1)

Agreed 2026-11-26.

1. **Outcome:** a personal macOS menu-bar app that gives every screen *and* every desktop (Space) its own wallpaper, fed automatically from Wallhaven.
2. **Done-definition:** a week of normal use without opening System Settings → Wallpaper.
3. **v1 slice:**
   - Source: Wallhaven API, no key, SFW only (`purity=100`), `sorting=toplist`, `topRange=1M`.
   - Category checkboxes in the menu: General, Anime, People — any combination; unticking the last one is refused (one always stays on). Default: General + Anime.
   - Size filter per screen: minimum resolution and ratio matched to that screen's pixel size (built-in 3024×1964 → `atleast=2560x1600`, `ratios=16x10,16x9`).
   - Every 3 hours, every desktop of every screen gets its own new image (no two targets share one in a rotation). "Next wallpaper" menu item rotates now. On/off switch pauses the timer.
   - Images saved to `~/Pictures/Wallpapers`, pruned to the newest 200.
   - Launch at login (toggle, default on).
   - Per-Space setting via private CoreGraphics/HIServices calls loaded at runtime (`CGSCopyManagedDisplaySpaces`, `DesktopPictureSetDisplayForSpace`, `DesktopPictureCopyDisplayForSpace`); absolute image paths on macOS 27+. Fallback when unavailable: public `NSWorkspace.setDesktopImageURL` on the current Space of each screen.
4. **v2 (not now):** live/video wallpapers (desktop-level window + AVPlayer, paused when occluded / on battery). Live desktops must be skipped by rotation.
5. **Out of scope:** Windows/iPhone, sync, gallery/editor, AI wallpapers, App Store.
6. **Fallback:** if the private calls fail on macOS 27, current-Space-only via public API.

Technique reference: approach studied from MMFoundation/WallpaperMachine (GPL-3.0) `DesktopSpaceWallpaperAPI.swift`; reimplemented from the public ABI notes it cites, no code copied. Wallflow is MIT.

## v2 — live wallpapers (agreed 2026-11-26)

1. **Sources, in priority order:** your own videos in `~/Movies/Wallflow` (mp4/mov/m4v) → Pexels videos (free key pasted in the menu, stored in Keychain; downloads in `~/Movies/Wallflow/Pexels`, newest 15 kept) → slow pan/zoom over an already-downloaded Wallhaven still (no setup).
2. **Per desktop:** "Live Wallpaper on This Desktop" toggles the desktop you're on. Keyed by Space UUID, persisted.
3. **Playback:** always muted; plays only when its desktop is active, the window isn't fully covered, not Low Power Mode, and not on battery when "Pause on Battery" (default on). Never keeps the display awake.
4. **Rotation:** live desktops get a new item on each rotation and on Next; still rotation and fill-missing skip live desktops.
5. **Poster:** each live desktop's macOS wallpaper is set to a frame of its video (or the pan/zoom image) so Mission Control and the moment before playback match.
6. **Technique:** borderless window at desktop level, without canJoinAllSpaces, pinned to one Space with `CGSAddWindowsToSpaces` / `CGSRemoveWindowsFromSpaces` (ManagedSpaceID from `CGSCopyManagedDisplaySpaces`). Verified on macOS 27.0.1: window ended on Space 1881 only.

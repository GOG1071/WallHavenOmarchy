# Wallpapers (local.wallpaper)

Per-monitor wallpapers for Omarchy, with SFW Wallhaven search.

## Install
Needs Omarchy 4 (curl, file and coreutils are already there).

    omarchy plugin add https://github.com/GOG1071/WallHavenOmarchy.git --enable

To develop from a clone, link it into the plugin folder instead:

    ln -s "$PWD" ~/.config/omarchy/plugins/local.wallpaper
    omarchy restart shell
    omarchy plugin enable local.wallpaper

Plugins run unsandboxed inside the Omarchy shell, so read the code before installing.

## Use
- Bar icon: left click opens the panel, right click changes wallpapers now.
- In the panel: pick a monitor (or All), double click a picture to set it, star it to keep it.
- Click selects a picture; Ctrl+click adds or removes one, Shift+click selects a range
  (Ctrl+Shift+click adds the range). Esc clears the selection.
- Right click opens a menu for the selected pictures: set on the chosen monitor, spread them
  across monitors (one per monitor, in order), add to or remove from favorites, select all.
- Tabs: Wallhaven search, Favorites, Local (images in ~/WallPaper, up to 3 folders deep).
- ⚙ Settings (bottom right) opens a side sheet: auto-change interval and source, reset, and
  the lock screen options. Auto-change draws from Favorites, Local, or the current search.
- Every change, picked or automatic, crossfades to the new picture.

## Lock screen
Optional. Gives each monitor its own lock picture, and settings for what an idle lock does:

    ~/.config/omarchy/plugins/local.wallpaper/lockscreen/lockscreen.sh install

Then pick "Lock screen" in the panel. It clones Omarchy's lock screen into
`~/.config/omarchy/plugins/<user>.lock/` and applies `lockscreen/lock.patch`, which changes
the picture (with its crossfade), the blur, the clock, media controls and idle dimming, not
the password or fingerprint code. After updating this plugin, run `install` again.

Settings (⚙ with "Lock screen" picked), each with its own switch:
- Blur: how strong the blur is.
- Dim when idle: how dark (0% is black), how long the fade takes, and how many seconds
  without input before it starts.
- Brightness when idle: the monitors' own backlight (over DDC/CI, needs `ddcutil`) once
  the dim fade is done, put back on wake.
- Monitor off: seconds before the monitors turn off, counted from the end of the dim
  (or from Omarchy's 5 s idle run-up when dim is off).

- The clone does not follow Omarchy updates. A post-update hook warns when the original
  changes; run `lockscreen.sh install` again.
- `lockscreen.sh uninstall` returns to Omarchy's lock screen.
- If the lock screen ever misbehaves: press Ctrl+Alt+F3, log in, then run
  `~/.config/omarchy/plugins/local.wallpaper/lockscreen/lockscreen.sh rescue`,
  and go back with Ctrl+Alt+F1 (or F2).
- Uninstall the lock screen before removing this plugin.

## Files
- Downloads: ~/WallPaper/wallhaven/ (never deleted automatically)
- Settings: ~/.local/state/local.wallpaper/state.json (lock screen: lock.json)

## Commands
    omarchy-shell shell toggle local.wallpaper '{}'   # open or close the panel
    omarchy-shell localwallpaper set DP-1 /path/to/image.jpg
    omarchy-shell localwallpaper reset DP-1           # back to the theme wallpaper
    omarchy-shell localwallpaper setLock DP-1 /path/to/image.jpg
    omarchy-shell localwallpaper resetLock DP-1
    omarchy-shell localwallpaper next
    omarchy-shell localwallpaper state

## Limits
- Pictures are drawn above Omarchy's background, so theme switches do not replace them.
- Without the lock screen step, the lock screen shows the theme wallpaper.
- Still images only (jpg, png, webp). Wallhaven allows 45 searches a minute.

## Develop
    node --test tests/model.test.js
    QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software /usr/lib/qt6/bin/qmltestrunner -input tests/tst_crossfade.qml
    omarchy restart shell                     # load code changes
    omarchy plugin disable local.wallpaper    # turn it off

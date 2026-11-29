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
- In the panel: pick a monitor (or All), click a picture to set it, star it to keep it.
- Tabs: Wallhaven search, Favorites, Local (images in ~/WallPaper, up to 3 folders deep).
- Auto-change draws from Favorites, Local, or the current search.

## Files
- Downloads: ~/WallPaper/wallhaven/ (never deleted automatically)
- Settings: ~/.local/state/local.wallpaper/state.json

## Commands
    omarchy-shell shell toggle local.wallpaper '{}'   # open or close the panel
    omarchy-shell localwallpaper set DP-1 /path/to/image.jpg
    omarchy-shell localwallpaper reset DP-1           # back to the theme wallpaper
    omarchy-shell localwallpaper next
    omarchy-shell localwallpaper state

## Limits
- Pictures are drawn above Omarchy's background, so theme switches do not replace them.
- The lock screen still shows the theme wallpaper.
- Still images only (jpg, png, webp). Wallhaven allows 45 searches a minute.

## Develop
    node --test tests/model.test.js
    omarchy restart shell                     # load code changes
    omarchy plugin disable local.wallpaper    # turn it off

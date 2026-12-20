# Omac Dock

A macOS-style dock for the [Omarchy](https://omarchy.org) shell: a frosted shelf along a screen edge whose icons swell under the pointer and push their neighbours apart, with a dot under every running app, its name beside the one hovered, and a bounce while an app starts.

It runs as an Omarchy shell **service plugin** (`pphat.omac-dock`) and replaces the stock dock. It is listed on the [Omarchy plugin marketplace](https://plugins.omarchy.org/plugin.html?id=pphat.omac-dock).

[![Omac Dock demo: clicking an app to minimize and restore it, magnification, and moving the dock between screen edges](docs/demo.gif)](docs/demo.mp4)

*Click the preview for the full-quality video.*

## Features

- **Magnification** — the icon under the pointer grows and its neighbours swell and make room.
- **Running indicators** — a dot under every app with an open window; pinned apps keep their slot whether or not they run.
- **Launch bounce** — an icon bounces while its app starts.
- **Click to toggle** — as macOS's dock with minimize-on-click: clicking the app in front minimizes its windows on this workspace to the dock, and clicking it again brings them all back. Clicking any other app brings forward its window on the current workspace first, then a minimized one, then one elsewhere; clicking again cycles through them. Middle-click always opens a new window. Windows brought back to the current workspace come to the front without taking focus, which follows the mouse onto them as usual, and the pointer stays on the dock.
- **Minimize animation** — like macOS's scale effect, a window hidden from the dock shrinks into its icon and grows back out of it when restored. Off when Omarchy's reduced motion is on.
- **Minimize support** — windows minimized to `special:minimized` stay in the dock and come back to the current workspace on click.
- **Drag to reorder** — drag an app along the dock and the icons it passes step aside; dropping saves the new order to `dock.pinned`. A running app dropped among the pinned ones is pinned there. Separators and the apps button stay put.
- **App grid** — the apps button at the end opens a searchable grid of every app on a frosted card that matches the dock: type to filter, arrows to move, Enter to launch, Esc to close, right-click to keep an app in the dock or take it out. Apps already in the dock carry an accent dot.
- **Any edge** — drag the apps button toward another screen edge to move the dock there. The bar's edge is skipped.
- **Settings menu** — right-click the apps button for position, workspace layout (tiling / floating / scrolling), visibility, and rounded window corners.
- **Rounded windows** — optionally, app windows and their borders get rounded corners to match the shelf while the dock runs. Off by default; check *Round Window Corners* in the settings menu to turn it on.
- **Stock dock off** — turns Omarchy's stock dock off when it starts, and again if `omarchy dock visibility` turns it back on, so the two never show together.
- **Fullscreen aware** — hides while a fullscreen window covers its screen.
- **Web and TUI apps** — windows from Omarchy web apps and terminal apps are matched to the launcher entry that opened them.

## Requirements

- Omarchy with the Quickshell-based shell (plugins in `~/.config/omarchy/plugins/`)
- Hyprland
- `hyprctl`, `jq` and `bash`, which Omarchy installs

## Installation

Add and enable the plugin, as its [marketplace listing](https://plugins.omarchy.org/plugin.html?id=pphat.omac-dock) shows:

```sh
omarchy plugin add https://github.com/pphatdev/omac-dock --enable
```

To work on it instead, clone it anywhere and link it into the shell's plugin directory under its id:

```sh
git clone git@github.com:pphatdev/omac-dock.git ~/Projects/omac-dock
ln -s ~/Projects/omac-dock ~/.config/omarchy/plugins/pphat.omac-dock
omarchy plugin enable pphat.omac-dock
```

Then restart the shell to load the plugin:

```sh
omarchy-restart-shell
```

Once running, the dock turns the stock dock off itself (`omarchy dock visibility off`), so the two never show together. Together, these leave this in `~/.config/omarchy/shell.json`:

```jsonc
{
  "dock": {
    "visibility": "off"          // keeps the stock dock away
  },
  "plugins": [
    { "id": "pphat.omac-dock" }
  ]
}
```

### Updating

```sh
omarchy plugin update pphat.omac-dock
omarchy-restart-shell
```

### Uninstalling

Remove the plugin, which also takes it out of `plugins`:

```sh
omarchy plugin remove pphat.omac-dock
```

Then bring the stock dock back (`first-app` is Omarchy's default) and restart the shell:

```sh
omarchy dock visibility first-app
omarchy-restart-shell
```

If *Round Window Corners* was on, its Hyprland toggle (`~/.local/state/omarchy/toggles/hypr/omac-dock-corners.lua`) is deleted once the plugin is gone from `plugins`; delete it by hand if it remains, then run `omarchy-restart-hyprctl`.

### Keybinding for the app grid

The grid can also be opened or closed over IPC, for example from a Hyprland keybinding:

```sh
qs ipc -p /usr/share/omarchy/shell call pphat.omac-dock apps
```

## Configuration

The dock's own settings live in its entry in `shell.json`'s `plugins` list — never in `dock`, which the dock keeps `"off"`. They can be changed from the apps button's right-click menu or by hand:

| Key          | Values                                       | Default     |
| ------------ | -------------------------------------------- | ----------- |
| `position`   | `top`, `bottom`, `left`, `right`             | `bottom`    |
| `visibility` | `always`, `first-app`, `hidden`, `off`       | `hidden`    |
| `windowCorners` | `rounded`, `theme`                        | `theme`     |

- `always` — always shown
- `first-app` — shown until the workspace has a window
- `hidden` — revealed only while the pointer is at its edge
- `off` — never shown

If the saved position is the bar's edge, the dock uses the opposite edge.

`windowCorners: "rounded"` copies [`hypr/rounded-corners.lua`](hypr/rounded-corners.lua) into Omarchy's Hyprland toggles (`~/.local/state/omarchy/toggles/hypr/omac-dock-corners.lua`) and reloads Hyprland when it changes. Edit that file's `rounding` to change the radius. The toggle is removed when the setting is `theme` or the plugin is taken out of `plugins`.

**Pinned apps** come from `dock.pinned`, the same list the stock dock uses, so `omarchy dock pin <app>` / `omarchy dock unpin <app>` keep working.

**Per-app click behaviour** can be set with `X-Omarchy-Dock-Click` in the app's `.desktop` entry:

- `new` — always launch a new window
- `workspace` — only bring back a window from the current workspace, otherwise launch

Sizing (icon size, magnification strength and reach, gaps) is tuned at the top of [Dock.qml](Dock.qml).

## Troubleshooting

### Two docks on screen

The dock turns the stock one off whenever it finds it on — when it starts, and if `omarchy dock visibility` brings it back — so two docks mean this plugin is not running yet, or is older than 1.2.0, which added this. Restart the shell so it loads, or update it:

```sh
omarchy plugin update pphat.omac-dock
omarchy-restart-shell
```

`dock.visibility` in `shell.json` should then read `"off"`. The dock's own visibility lives in its `plugins` entry, not there (see [Configuration](#configuration)).

### An app shows twice

A pinned icon with no dot, and the same app again as a running icon after the separator, means the window was matched to a different desktop entry than the one pinned. Pins are desktop-file ids (`dock.pinned`); a window is matched to an entry by its Wayland app id (its Hyprland class), and icons are grouped by that entry's id. When the two ids differ, the dock shows two icons.

This depends on how the system's apps are installed, so it shows on some machines and not others. Common causes:

- **Flatpak and native installs side by side** — `org.mozilla.firefox.desktop` and `firefox.desktop` both claim the window.
- **Distro or AUR naming** — `code`, `visual-studio-code` and `com.microsoft.VSCode` for the same editor.
- **A copy in `~/.local/share/applications`** under a different filename than the system entry.
- **No `StartupWMClass`** in the entry, so the match is a guess.

To check, compare the window's class with the pinned id:

```sh
hyprctl clients -j | jq -r '.[].class' | sort -u
jq '.dock.pinned' ~/.config/omarchy/shell.json
```

Then pin the entry the window resolves to (`omarchy dock unpin <old>` and `omarchy dock pin <id>`), remove the duplicate `.desktop` file, or add `StartupWMClass=<class>` to the entry you want to keep.

## Project layout

| Path                    | Purpose                                                                 |
| ----------------------- | ----------------------------------------------------------------------- |
| `manifest.json`         | Plugin manifest (`service` entry point)                                 |
| `Dock.qml`              | The dock: config, windows, layout, menus, animations                    |
| `AppGrid.qml`           | The searchable app grid                                                 |
| `DockModel.js`          | Pure logic with no Quickshell dependency (positions, ordering, window picking, app matching) |
| `i18n/`                 | UI strings: `en.json` and `km.json` (Khmer)                             |
| `hypr/rounded-corners.lua` | Hyprland toggle for rounded window corners                           |
| `scripts/minimize-windows` | Minimizes windows to the dock (Omarchy's own command is a no-op while the stock dock is off) |
| `scripts/focus-window`     | Brings a window forward from the dock, raising it without focus and leaving the pointer where it is |
| `scripts/sync-corners`     | Installs or removes the rounded-corners toggle, atomically and never through a symlink |
| `tests/`                | Unit tests for `DockModel.js`, the translations and `scripts/sync-corners` |
| `docs/`                 | Demo video and its GIF preview                                          |
| `preview.png`           | Marketplace preview image                                               |
| `llms.txt`              | Summary and links for AI agents ([llmstxt.org](https://llmstxt.org))     |

## Development

The logic in `DockModel.js` is kept free of Quickshell so it can be tested with Node's built-in test runner:

```sh
node --test tests/*.test.cjs
```

To add a translation, copy `i18n/en.json` to `i18n/<lang>.json` and translate the values.

After editing the QML, restart the shell with `omarchy-restart-shell`: `omarchy-shell shell reloadPlugins` keeps the previously compiled component and runs the old code.

`AppGrid.qml` is loaded with a `Loader` by URL rather than used as a type: the shell's `qs:` scheme does not resolve a plugin's sibling files as types, and a failed type lookup stops the whole dock from loading without logging an error.

## License

[MIT](LICENSE). Parts of the dock's logic are adapted from Omarchy's built-in dock, which is MIT-licensed by David Heinemeier Hansson; its notice is kept in [LICENSE](LICENSE).

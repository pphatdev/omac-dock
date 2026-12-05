# Omac Dock

A macOS-style dock for the [Omarchy](https://omarchy.org) shell: a frosted shelf along a screen edge whose icons swell under the pointer and push their neighbours apart, with a dot under every running app, its name beside the one hovered, and a bounce while an app starts.

It runs as an Omarchy shell **service plugin** (`pphat.omac-dock`) and replaces the stock dock.

## Features

- **Magnification** — the icon under the pointer grows and its neighbours swell and make room.
- **Running indicators** — a dot under every app with an open window; pinned apps keep their slot whether or not they run.
- **Launch bounce** — an icon bounces while its app starts.
- **Smart click** — clicking an app brings forward its window on the current workspace first, then a minimized one, then one elsewhere; clicking again cycles through them. Middle-click always opens a new window.
- **Minimize support** — windows minimized to `special:minimized` stay in the dock and come back to the current workspace on click.
- **Drag to reorder** — drag icons to rearrange them; pinned order is saved back to `dock.pinned`.
- **App grid** — the apps button at the end opens a searchable grid of every app (type to filter, arrows to move, Enter to launch, Esc to close; right-click to pin/unpin).
- **Any edge** — drag the apps button toward another screen edge to move the dock there. The bar's edge is skipped.
- **Settings menu** — right-click the apps button for position, workspace layout (tiling / floating / scrolling) and visibility.
- **Fullscreen aware** — hides while a fullscreen window covers its screen.
- **Web and TUI apps** — windows from Omarchy web apps and terminal apps are matched to the launcher entry that opened them.

## Requirements

- Omarchy with the Quickshell-based shell (plugins in `~/.config/omarchy/plugins/`)
- Hyprland

## Installation

Clone (or symlink) the plugin into the shell's plugin directory under its id:

```sh
git clone git@github.com:pphatdev/omac-doc.git ~/Projects/omac-dock
ln -s ~/Projects/omac-dock ~/.config/omarchy/plugins/pphat.omac-dock
```

Then enable it in `~/.config/omarchy/shell.json` and turn the stock dock off:

```jsonc
{
  "dock": {
    "visibility": "off"          // keeps the stock dock away
  },
  "plugins": [
    { "id": "pphat.omac-dock", "visibility": "always" }
  ]
}
```

Restart the shell to load it.

## Configuration

The dock's own settings live in its entry in `shell.json`'s `plugins` list — never in `dock`, which must stay `"off"`. They can be changed from the apps button's right-click menu or by hand:

| Key          | Values                                       | Default     |
| ------------ | -------------------------------------------- | ----------- |
| `position`   | `top`, `bottom`, `left`, `right`             | `bottom`    |
| `visibility` | `always`, `first-app`, `hidden`, `off`       | `hidden`    |

- `always` — always shown
- `first-app` — shown until the workspace has a window
- `hidden` — revealed only while the pointer is at its edge
- `off` — never shown

If the saved position is the bar's edge, the dock uses the opposite edge.

**Pinned apps** come from `dock.pinned`, the same list the stock dock uses, so `omarchy dock pin <app>` / `omarchy dock unpin <app>` keep working.

**Per-app click behaviour** can be set with `X-Omarchy-Dock-Click` in the app's `.desktop` entry:

- `new` — always launch a new window
- `workspace` — only bring back a window from the current workspace, otherwise launch

Sizing (icon size, magnification strength and reach, gaps) is tuned at the top of [Dock.qml](Dock.qml).

## Project layout

| Path                    | Purpose                                                                 |
| ----------------------- | ----------------------------------------------------------------------- |
| `manifest.json`         | Plugin manifest (`service` entry point)                                 |
| `Dock.qml`              | The dock: config, windows, layout, menus, animations                    |
| `AppGrid.qml`           | The searchable app grid                                                 |
| `DockModel.js`          | Pure logic with no Quickshell dependency (positions, ordering, window picking, app matching) |
| `i18n/en.json`          | UI strings                                                              |
| `tests/`                | Unit tests for `DockModel.js`                                           |

## Development

The logic in `DockModel.js` is kept free of Quickshell so it can be tested with Node's built-in test runner:

```sh
node --test tests/*.test.cjs
```

To add a translation, copy `i18n/en.json` to `i18n/<lang>.json` and translate the values.

## License

TBD

# weather-plus

A bar widget for the [Omarchy](https://omarchy.org) shell that replaces
the built-in weather widget. It merges the simple built-in weather pill
and popup (`weather-plus`) with the full **Weather Plus** forecast and
radar view, in one plugin and one repository.

Clicking the pill opens the compact weather popup. Its footer has a
**Details** button that opens the full Weather Plus view: the detailed
forecast, warnings and the map. The map opens as a text (braille) map by
default; the animated radar is one click away in the same footer.

The compact popup includes a **city editor** (gear icon) to manage world-clock cities
from the world clock (Elsewhen) list stored in `~/.config/omarchy/shell.json`: search and add
cities, remove them, and reorder by dragging. The editor has **Appearance** and **Cities** tabs
(bar display and temperature unit in Appearance). The popup resets to the home/current city when opened.

Forecasts and place search work anywhere. The radar map follows the chosen
place: inside yr.no's Nordic coverage it uses yr.no's radar (observations,
nowcast, lightning and themed masks); everywhere else it uses RainViewer's
global radar and OpenStreetMap raster tiles. Outside the North the loop
shows only the last two hours of scans (10-minute steps) — there is no
nowcast, lightning or weather warning there.

Shows weather warnings for your location in Sweden (SMHI), Norway (MET Norway) and Finland (FMI).
The bar pill can show the icon, temperature, or icon+temperature (configurable in the plugin’s
bar entry settings / city editor display selector).

Follows Omarchy's theming colors, including the Radar!

Languages: Swedish, Norwegian, Danish, Finnish or English, following the
language chosen in Omarchy, else the system locale; English for anything else.

![Bar widget](screenshots/bar-widget.png)

![Compact popup](screenshots/compact-popup.png)

![Full Weather Plus view](screenshots/details-view.png)

## Install

```sh
omarchy plugin add https://github.com/fbnmtz/weather-plus.git --enable
```

`omarchy plugin add` clones the repository into
`~/.config/omarchy/plugins/weather-plus`, validates `manifest.json`, installs no
separate dependency packages, rescans Omarchy's shell plugins, and, with
`--enable`, enables `weather-plus`. Non-interactive installs should also pass
`--yes`; on Omarchy, `omarchy plugin add` requires confirmation unless `--yes`
is given.

### Required dependencies

The weather pill, forecast, warnings and radar need:

- `curl`, for HTTPS requests
- `git`, for `omarchy plugin add` / updates
- `jq`, used by Omarchy's weather helper
- ImageMagick (`imagemagick`, `magick`), for radar image processing
- `bash`, `coreutils`, and `omarchy` / `omarchy-shell`

On Omarchy/Arch these are normally already installed; if not:

```sh
omarchy pkg add curl git jq imagemagick
```

`cargo` / Rust are **not** needed for the weather pill, forecast, warnings, or
radar. They are only needed for the optional **Terminal** map renderer and for
building the optional `tmaps` CLI; see below.

Enabling the plugin puts it in the built-in weather widget's place in the bar.
Disabling or removing it brings the built-in back.

## Uninstall

Disable `weather-plus` but keep the files:

```sh
omarchy plugin disable weather-plus
# disabling removes it from the bar and restores the built-in weather widget;
# to re-enable: omarchy plugin enable weather-plus
```

Uninstall/remove it:

```sh
omarchy plugin remove weather-plus
# non-interactive: omarchy plugin remove weather-plus --yes
```

`omarchy plugin remove` disables it first, removes
`~/.config/omarchy/plugins/weather-plus` (a `git clone` is deleted; a symlink is
unlinked, not its target), restores `omarchy.weather`, and rescans plugins.
Omarchy updates `~/.config/omarchy/shell.json`; no manual edit is needed.
If a non-git plugin directory is removed without `.git`, Omarchy may move it
to `~/.config/omarchy/plugins/.weather-plus.bak.*` instead of deleting it.
Then, if no shell restart is triggered, run `omarchy restart shell` or
`omarchy-shell shell rescanPlugins`.

Optional cache cleanup; this removes downloaded radar/map caches and the
`weather-plus` cache (up to ~100MB):

```sh
rm -rf ~/.cache/weather-plus
```

Cache locations include `~/.cache/weather-plus/tiles/`,
`~/.cache/weather-plus/terminal-frame/`, and
`~/.cache/weather-plus/terminal-map/`. The optional renderers are separate
packages; removing `weather-plus` does not uninstall them. To remove the
optional terminal renderer, if installed:

```sh
rm -f "${XDG_BIN_HOME:-$HOME/.local/bin}/weather-plus-terminalmap-frame"
cargo uninstall tmaps
# or, if installed with Homebrew: brew uninstall tmaps
```

`~/.local/state/omarchy/settings/weather.json` stores the weather location and
is shared with Omarchy's built-in weather widget; `omarchy plugin remove
weather-plus` does not delete it. Remove it only if you also no longer want
`omarchy.weather`. `~/.cache/weather-plus` is safe to delete; it is rebuilt.

## Use

Just click around, some advanced motions do exist however:

| Action | Result |
|---|---|
| Left click | Open or close the compact weather popup |
| **Details** at the bottom of the compact popup | Open the full Weather Plus forecast and radar view |
| ‹ / › in the compact popup footer | Step through the cities tracked in the world clock (Elsewhen); the bar and **Details** follow the chosen city |
| Gear (⚙) in the compact popup | Open the city editor (Appearance/Cities tabs): manage world-clock cities (search/add, remove, reorder) saved in `~/.config/omarchy/shell.json`; set bar display and temperature unit in **Appearance** |
| Click the temperature | Toggle between Celsius and Fahrenheit |
| On open | The compact popup starts on the world clock's current (home) city |
| Right click | Notification with current weather |
| Middle click, or `r` in the panel | Refresh now |
| Click the place name, or Enter in the panel | Search for a location, or pick a favourite |
| Click the ☆ / ★ on a search result | Add or remove that place as a favourite |
| Click a warning | Show the advice that comes with it |
| Click **Radar ‹**, or → / `l` in the panel (← / `h` closes) | Hide/show the map beside the forecast (shown by default) |
| **Terminal** / **Visual** at the bottom of the map | Switch between the braille OSM frame (default) and the animated radar |
| **↗** (in Terminal mode) | Open the full tmaps TUI in a terminal near the map |
| Mouse wheel on the braille map, `+` / `−` | Zoom the terminal map (the middle button re-centres it) |
| → / ← (`l` / `h`) in Terminal mode | Pan the braille map; with the radar they hide/show it |
| `+` / `−` or the mouse wheel on the radar | Zoom the radar map |
| Click the radar map, or `p` | Pause or play the radar loop |
| `,` / `.` | Step the radar loop back or forward a frame |
| ↑ / ↓ (`k` / `j`), Tab | Scroll the panel, switch to the neighbouring panel |
| `omarchy-shell omarchy.weather toggle` / `edit` / `refresh` / `radar` | The same, from a keybind |
| `omarchy-shell omarchy.weather terminal` / `visual` | Select the map mode (and open the panel for Terminal) |
| `omarchy-shell omarchy.weather terminalWindow` | Open the positioned tmaps window |
| `omarchy-shell omarchy.weather favorite next` / `favorite previous` | Switch to the next or previous favourite |

Settings live on the widget's entry in `~/.config/omarchy/shell.json` (including `barDisplay`).

### Terminal map (optional)

**Terminal** in the footer swaps the map box in the panel for a braille
OpenStreetMap frame rendered inside the panel — no second window, no terminal
emulator needed. It is an *alternative base map*: the radar's rain, nowcast
and lightning stay in **Visual**. The mouse wheel (or `+`/`−`) zooms, arrows
pan, and the zoom number in the corner re-centres the place. City and
neighbourhood names are drawn in the theme's accent colour so they stand out
from the braille basemap; both colours follow the current Omarchy theme. The
frame is rendered on demand, so it is still when you are not changing the view.

The **Terminal** map itself needs no extra package beyond the required
`curl`, ImageMagick, and Omarchy dependencies. Its *embedded* braille renderer
and the *optional* `tmaps` TUI need **Cargo + Rust**. They are separate:
`scripts/install-terminalmap-frame` builds `weather-plus-terminalmap-frame`;
`tmaps` is a separate CLI installed from `morellodev/tmaps`. The weather radar
works without either.

#### 1. Install `cargo`

On Omarchy/Arch, Cargo is provided by the `rust` package; there is no separate
`cargo` Arch package. Choose one Rust toolchain, not both `rust` and `rustup`:

```sh
# Omarchy/Arch Rust toolchain
omarchy pkg add rust
cargo --version
rustc --version
```

Current Arch `rust` provides `cargo` and `rustc`. `tmaps` needs **Rust 1.96 or
newer**. If the packaged toolchain is older, use `rustup` instead:

```sh
omarchy pkg add rustup
rustup default stable       # or: rustup toolchain install stable && rustup default stable
rustup update stable        # update if `rustc --version` is below 1.96
rustc --version             # must be >= 1.96 for tmaps
cargo --version
```

`omarchy pkg add` installs Arch packages through `pacman`; `rustup` is an Arch
package, not a `tmaps` package. `cargo install` does **not** install `cargo`
itself. Ensure `~/.cargo/bin` is in `PATH` for `tmaps`, and
`${XDG_BIN_HOME:-$HOME/.local/bin}` for `weather-plus-terminalmap-frame`:

```sh
export PATH="$HOME/.cargo/bin:${XDG_BIN_HOME:-$HOME/.local/bin}:$PATH"
# persist this in ~/.bashrc or ~/.profile; on Omarchy, restart the shell afterwards
command -v cargo
command -v tmaps                         # after installing tmaps
command -v weather-plus-terminalmap-frame
```

#### 2. Optional: embedded Terminal map renderer

Install the renderer; no sudo; installed as
`${XDG_BIN_HOME:-$HOME/.local/bin}/weather-plus-terminalmap-frame`:

```sh
scripts/install-terminalmap-frame
```

The script checks `cargo`, prepends `$HOME/.cargo/bin` to `PATH`, builds
`tools/terminalmap-frame` in release mode, and installs `weather-plus-terminalmap-frame`.
It builds a tiny wrapper around [TerminalMap](https://github.com/psmux/TerminalMap)'s
SDK at a pinned commit. Its vector-tile cache lives under
`~/.cache/weather-plus/terminal-frame/`. Without it the button shows a hint
in the shell journal and the radar keeps working.

#### 3. Optional: `tmaps` TUI

**↗**, or `omarchy-shell omarchy.weather terminalWindow`, opens the full
[tmaps](https://github.com/morellodev/tmaps) TUI. With `foot` on Hyprland the
window is made floating and placed exactly over the map box (the old string
dispatchers and the newer Lua ones are both supported).

`tmaps` is **not** an Arch package in Omarchy's `omarchy pkg add` flow and is
not installed by `omarchy plugin add`. After installing `cargo`, install it
from its git repository:

```sh
cargo install --locked --git https://github.com/morellodev/tmaps --rev 0141af19603124de2ba0e121d64d842c1ae321b8 tmaps
# verify:
command -v tmaps
tmaps --version
```

`cargo install` installs the `tmaps` binary, usually in `~/.cargo/bin/tmaps`.
Persist `export PATH="$HOME/.cargo/bin:$PATH"` in your shell profile if
`command -v tmaps` finds nothing. If you use rustup without modifying `PATH`,
either export `$HOME/.cargo/bin` as above or add a symlink:
`ln -s ~/.cargo/bin/tmaps ~/.local/bin/tmaps`.
`tmaps` is pinned to full commit `0141af19603124de2ba0e121d64d842c1ae321b8`
(`v0.3.0`); `--locked` alone does not pin the `tmaps` repository revision.

The plugin picks the first available terminal from `foot`, `kitty`,
`alacritty`, `ghostty`, `wezterm`, `xterm` and `x-terminal-emulator`. Set
`WEATHER_PLUS_TERMINAL` to one of those names to override the choice. tmaps'
config, tile cache and saved view are isolated under
`~/.cache/weather-plus/terminal-map/`, so your own tmaps places and last view
are untouched. Only coordinates rounded to four decimals are handed over —
never the place name or any radar frame.

## Development

`BarWidget.qml` (the pill) is loaded once per monitor and hosts two panels:
`simple/Panel.qml` is the compact popup from the built-in weather widget, and
`Panel.qml` is the full Weather Plus view it opens through the **Details**
button. The Weather Plus panel is only built while it is needed; its data
lives in `Service.qml`, the one data source (fetching, cache, radar, IPC)
behind every monitor. `Model.js` and `simple/Model.js` hold the pure logic as
plain JavaScript.

```sh
npm test                    # model, shader build, Qt and service tests
RADAR_RENDER_TESTS=1 npm test # also check shader pixels with offscreen OpenGL
scripts/build-shaders       # compile shaders/*.frag to .qsb (dev-sync runs it)
scripts/dev-sync            # copy into ~/.config/omarchy/plugins/ (hot-reloads)
scripts/dev-sync --enable
scripts/lint                # qmllint against the installed Omarchy shell
```

### Base map

`map/` (~7 MB) holds the Nordic base map tiles and `places.json` for labels.
The tiles are water/road/border masks that `shaders/mapdata.frag` colours with
the theme. Outside that area the service fetches OSM raster tiles on demand
into `~/.cache/weather-plus/tiles/` (four at a time,
cached for 30 days) and shows the raw OSM map instead of the themed masks.
Rebuilding the Nordic masks from OpenStreetMap needs ~6 GB of downloads
(regions in `scripts/basemap-regions.txt`) into the git-ignored `build/`:

```sh
uv run scripts/build-basemap.py   # download, extract, render, places
```

## Credits

- `weather-plus` plugin by [fbnmtz](https://github.com/fbnmtz), MIT license; source: [github.com/fbnmtz/weather-plus](https://github.com/fbnmtz/weather-plus)
- [Nordic Weather for Omarchy](https://github.com/nameproof/nordic-weather) by [nameproof](https://github.com/nameproof), MIT license; original `Copyright (c) 2026 nameproof`; plugin `io.github.nameproof.nordic-weather`, **Nordic Weather** v1.4.0, `omarchy.clonedFrom: omarchy.weather`, **service + bar-widget**; `weather-plus` carries forward its detailed forecast, Nordic radar, warnings, favorites, service/panel structure, and MIT-licensed code
- Omarchy built-in **Weather** `omarchy.weather` by **Omarchy**, MIT license; v1.0.0; `Weather pill with detail popup`; `bar-widget`; `settingsForm: weatherSettings`; source `shell/plugins/panels/weather/` in [Omarchy](https://github.com/omacom/omarchy) (`https://omarchy.org`); simple pill/popup originates from `omarchy.weather`, `weather-plus` replaces it and `manifest.json` records `omarchy.clonedFrom: omarchy.weather`, and disabling/removing `weather-plus` restores it
- Built for the [Omarchy](https://omarchy.org) shell (Quickshell/QML)
- Full **Weather Plus** forecast/radar view merged into `weather-plus`
- Weather: [MET Norway](https://api.met.no), [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)
- Radar and lightning in the North: [yr.no](https://www.yr.no)
- Radar elsewhere: [Weather data by RainViewer](https://www.rainviewer.com)
- Map: © [OpenStreetMap](https://www.openstreetmap.org/copyright) contributors, ODbL
- Place search: [Open-Meteo](https://open-meteo.com/en/docs/geocoding-api)
- Optional embedded terminal map renderer: `weather-plus-terminalmap-frame`, built around [TerminalMap](https://github.com/psmux/TerminalMap)'s SDK at a pinned commit; terminal-map tiles by [OpenFreeMap](https://openfreemap.org)
- Optional terminal map TUI: [tmaps](https://github.com/morellodev/tmaps) by morellodev, with tiles by [OpenFreeMap](https://openfreemap.org)
- Optional terminal map rendering uses [Rust/Cargo](https://www.rust-lang.org/tools/install); `tmaps` needs Rust 1.96 or newer
- Location when none is set: Omarchy's geo service (geo.omarchy.org)

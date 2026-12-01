# My Weather for Omarchy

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

Remove it with `omarchy plugin remove weather-plus`.
Optionally remove the cache that holds up to ~100MB:
`rm -rf ~/.cache/weather-plus`

Needs `curl` and ImageMagick (for the radar), both included in Omarchy.
The optional **Terminal** map view needs the small renderer built from
[TerminalMap](https://github.com/psmux/TerminalMap); the optional **↗** button
that opens the full TUI needs [tmaps](https://github.com/morellodev/tmaps).
The weather radar works without either.

Enabling the plugin puts it in the built-in weather widget's place in the bar.
Disabling or removing it brings the built-in back.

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

Install the renderer (Rust is needed once; no sudo, installed in
`~/.local/bin`):

```sh
scripts/install-terminalmap-frame
```

It builds a tiny wrapper around [TerminalMap](https://github.com/psmux/TerminalMap)'s
SDK at a pinned commit. Its vector-tile cache lives under
`~/.cache/weather-plus/terminal-frame/`. Without it the button shows a hint
in the shell journal and the radar keeps working.

**↗**, or `omarchy-shell omarchy.weather terminalWindow`, opens the full
[tmaps](https://github.com/morellodev/tmaps) TUI. With `foot` on Hyprland the
window is made floating and placed exactly over the map box (the old string
dispatchers and the newer Lua ones are both supported). tmaps needs Rust 1.96
or newer:

```sh
cargo install --locked --git https://github.com/morellodev/tmaps tmaps
# or: brew install morellodev/tap/tmaps
```

If rustup was installed without modifying your PATH and `command -v tmaps`
finds nothing, add a link: `ln -s ~/.cargo/bin/tmaps ~/.local/bin/tmaps`.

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

- Weather: [MET Norway](https://api.met.no), [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)
- Radar and lightning in the North: [yr.no](https://www.yr.no)
- Radar elsewhere: [Weather data by RainViewer](https://www.rainviewer.com)
- Map: © [OpenStreetMap](https://www.openstreetmap.org/copyright) contributors, ODbL
- Place search: [Open-Meteo](https://open-meteo.com/en/docs/geocoding-api)
- Optional terminal map: [tmaps](https://github.com/morellodev/tmaps) with tiles by [OpenFreeMap](https://openfreemap.org)
- Location when none is set: Omarchy's geo service (geo.omarchy.org)

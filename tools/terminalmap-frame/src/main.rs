//! One-shot renderer for Weather Plus' embedded braille map.
//!
//! TerminalMap's own binary is an interactive TUI. This tiny wrapper uses its
//! SDK to draw a single frame from explicit coordinates, strip the ANSI colour
//! escapes (QML Text renders plain Unicode) and print it as two aligned layers:
//! the braille basemap and the place labels. The shell plugin passes values as
//! argv, so nothing here is read from stdin or the user's environment beyond
//! XDG_CACHE_HOME for the tile cache.

use std::env;
use std::process::ExitCode;

use anyhow::{anyhow, Result};
use terminalmap::{config::MapConfig, widget::MapState};

fn number(raw: &str, name: &str, min: f64, max: f64) -> Result<f64> {
    let value: f64 = raw.parse().map_err(|_| anyhow!("invalid {name}: {raw}"))?;
    if !value.is_finite() || value < min || value > max {
        return Err(anyhow!("{name} out of range: {raw}"));
    }
    Ok(value)
}

fn usize_arg(raw: &str, name: &str, min: usize, max: usize) -> Result<usize> {
    let value: usize = raw.parse().map_err(|_| anyhow!("invalid {name}: {raw}"))?;
    if value < min || value > max {
        return Err(anyhow!("{name} out of range: {raw}"));
    }
    Ok(value)
}

/// Drop SGR/CSI escapes from TerminalMap's frame. Keeping only the braille
/// glyphs lets QML show the same drawing with the theme's text colour.
fn strip_ansi(input: &str) -> String {
    let mut out = String::with_capacity(input.len());
    let mut chars = input.chars().peekable();
    while let Some(ch) = chars.next() {
        if ch != '\u{1b}' {
            out.push(ch);
            continue;
        }
        match chars.peek().copied() {
            Some('[') => {
                chars.next();
                // CSI ends with a byte in @–~; every colour/size escape we
                // get from TerminalMap is in that range.
                while let Some(c) = chars.next() {
                    if ('@'..='~').contains(&c) {
                        break;
                    }
                }
            }
            Some(']') => {
                // OSC, if ever used: end at BEL or ST.
                chars.next();
                while let Some(c) = chars.next() {
                    if c == '\u{7}' {
                        break;
                    }
                    if c == '\u{1b}' && chars.peek() == Some(&'\\') {
                        chars.next();
                        break;
                    }
                }
            }
            _ => {}
        }
    }
    out
}

/// TerminalMap draws the basemap as braille cells and place names as real
/// characters. Split them into two same-sized layers so QML can paint labels
/// in the theme's accent colour while the map keeps the normal text colour.
fn split_layers(frame: &str) -> (String, String) {
    let normalized = frame.replace("\r\n", "\n");
    let mut base = String::with_capacity(normalized.len());
    let mut labels = String::with_capacity(normalized.len());
    for ch in normalized.chars() {
        if ('\u{2800}'..='\u{28ff}').contains(&ch) {
            base.push(ch);
            labels.push(' ');
        } else if ch == '\n' {
            base.push('\n');
            labels.push('\n');
        } else {
            base.push(' ');
            labels.push(ch);
        }
    }
    (base, labels)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn split_layers_keeps_cells_aligned() {
        let (base, labels) = split_layers("⠀A\r\n⣿B⠀");
        assert_eq!(base, "⠀ \n⣿ ⠀");
        assert_eq!(labels, " A\n B ");
    }

    #[test]
    fn strip_ansi_drops_colour_but_keeps_glyphs() {
        assert_eq!(strip_ansi("\x1b[38;5;196mA\x1b[39;49m⠀"), "A⠀");
    }
}

#[tokio::main]
async fn main() -> ExitCode {
    let args: Vec<String> = env::args().skip(1).collect();
    if args.len() != 5 {
        eprintln!("usage: weather-plus-terminalmap-frame LAT LON ZOOM COLS ROWS");
        return ExitCode::from(2);
    }
    let result = async {
        let lat = number(&args[0], "latitude", -90.0, 90.0)?;
        let lon = number(&args[1], "longitude", -180.0, 180.0)?;
        let zoom = number(&args[2], "zoom", 0.0, 20.0)?;
        let cols = usize_arg(&args[3], "columns", 10, 400)? as u16;
        let rows = usize_arg(&args[4], "rows", 5, 300)? as u16;

        let config = MapConfig {
            initial_lat: lat,
            initial_lon: lon,
            initial_zoom: Some(zoom),
            use_braille: true,
            show_labels: true,
            ocean_background: true,
            ..MapConfig::default()
        };
        let mut map = MapState::new(config).await?;
        map.set_size_from_terminal(cols, rows);
        let frame = map.render().await?;
        let plain = strip_ansi(&frame);
        let (base, labels) = split_layers(&plain);
        // Record separator on its own line: the shell splits the two layers
        // before handing them to QML as separate Text items.
        print!("{base}\n\u{1e}\n{labels}");
        Ok::<(), anyhow::Error>(())
    }
    .await;

    match result {
        Ok(()) => ExitCode::SUCCESS,
        Err(err) => {
            eprintln!("weather-plus terminal map: {err}");
            ExitCode::FAILURE
        }
    }
}

//! Design tokens. `Theme` mirrors the `--tt-*` custom properties of totemui-react.
//!
//! Tokens apply from the moment you set them, so a scope is a set and a deferred restore:
//!
//!     var night = totemui.theme.current().*;
//!     night.ink = .black;
//!     const outer = totemui.theme.set(night);
//!     defer _ = totemui.theme.set(outer);
const std = @import("std");
const dvui = @import("dvui");
const types = @import("types.zig");

const Color = dvui.Color;

/// The pixel font that every component uses, bundled under the SIL Open Font License.
pub const font_family = "Departure Mono";
pub const font_bytes = @embedFile("fonts/DepartureMono-Regular.otf");

pub const Theme = struct {
    /// The family of the text. A replacement must be known to DVUI (`dvui.addFont`).
    font: []const u8 = font_family,
    ink: Color = rgb(0x07070a),
    panel: Color = rgb(0x101015),
    line: Color = rgb(0x3c3c44),
    muted: Color = rgb(0x8a8a92),
    paper: Color = rgb(0xecebe6),
    blue: Color = rgb(0x7aa8ff),
    green: Color = rgb(0x3ee0a8),
    red: Color = rgb(0xff5c5c),
    pink: Color = rgb(0xf08ccc),
    /// Space between a component and its regions.
    gap: f32 = 8,

    pub fn tone(theme: *const Theme, name: types.Tone) Color {
        return switch (name) {
            inline else => |tag| @field(theme, @tagName(tag)),
        };
    }
};

var active: Theme = .{};

/// The tokens in effect.
pub fn current() *const Theme {
    return &active;
}

/// Replace the tokens and return the previous ones, as `dvui.alpha` does.
pub fn set(theme: Theme) Theme {
    defer active = theme;
    return active;
}

/// The color of a tone in the current theme.
pub fn tone(name: types.Tone) Color {
    return active.tone(name);
}

/// Register the bundled font and give DVUI's own widgets matching colors. Call it once, after the
/// window exists: `App.initFn` is the place for it.
pub fn install() void {
    dvui.themeSet(dvuiTheme(active));
}

const embedded_fonts = [_]dvui.Font.Source{
    .{ .family = dvui.Font.array(font_family), .bytes = font_bytes },
};

/// A DVUI theme made from the tokens, for scroll bars, text entries and other built-in widgets.
pub fn dvuiTheme(theme: Theme) dvui.Theme {
    const font: dvui.Font = .find(.{ .family = theme.font, .size = 8 });
    var result = dvui.themeGet();
    result.name = "TOTEMui";
    result.dark = true;
    result.focus = theme.blue;
    result.fill = theme.ink;
    result.text = theme.paper;
    result.border = theme.line;
    result.text_select = theme.blue;
    result.control = .{ .fill = theme.panel, .text = theme.paper, .border = theme.line };
    result.window = .{ .fill = theme.ink, .text = theme.paper, .border = theme.line };
    result.highlight = .{ .fill = theme.blue, .text = theme.ink, .border = theme.blue };
    result.err = .{ .fill = theme.red, .text = theme.ink, .border = theme.red };
    result.font_body = font;
    result.font_heading = font;
    result.font_title = font.withSize(16);
    result.font_mono = font;
    result.corner = .square;
    result.embedded_fonts = &embedded_fonts;
    return result;
}

/// `Color.fromHex` gives the same, but parsing nine strings exceeds the default comptime quota.
fn rgb(comptime hex: u24) Color {
    return .{ .r = hex >> 16, .g = hex >> 8 & 0xff, .b = hex & 0xff };
}

test "setting a theme returns the one it replaced" {
    var night = current().*;
    night.gap = 12;
    const outer = set(night);
    try std.testing.expectEqual(12, current().gap);
    _ = set(outer);
    try std.testing.expectEqual(8, current().gap);
}

test "tones name tokens" {
    try std.testing.expectEqual(current().pink, tone(.pink));
    try std.testing.expectEqual(0x7a, tone(.blue).r);
}

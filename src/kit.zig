//! The public building blocks, for components of your own: what the library's are made of.
//!
//!     const layout = totemui.kit.layout;
//!     const Painter = totemui.kit.pixels.Painter;

/// Pixel art, and the library's own pictures. Paint one with `Painter.art`.
pub const art = @import("kit/art.zig");
/// The focusable part of a control: events in logical pixels, focus ring, double click.
pub const control = @import("kit/control.zig");
/// Rows and columns with gaps, alignment and wrapping.
pub const layout = @import("kit/layout.zig");
/// The painter: whole logical pixels, dithers, pixel art.
pub const pixels = @import("kit/pixels.zig");
/// Text in CSS line boxes.
pub const text = @import("kit/text.zig");

test {
    @import("std").testing.refAllDecls(@This());
}

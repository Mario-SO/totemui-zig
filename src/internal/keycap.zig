//! The printed cap of a key.
const std = @import("std");
const dvui = @import("dvui");
const text = @import("../kit/text.zig");
const theme = @import("../theme.zig");
const types = @import("../types.zig");

/// Without a face the cap is paper, as modifiers are.
pub fn draw(src: std.lang.SourceLocation, label: []const u8, face: ?types.Face, opts: dvui.Options) void {
    const tone: types.Tone = if (face) |f| f.tone() else .paper;
    const defaults: dvui.Options = .{ .name = "Keycap", .padding = .{ .x = 7, .y = 5, .w = 7, .h = 4 } };
    text.draw(src, label, .{
        .color = theme.current().ink,
        .background = theme.tone(tone),
    }, defaults.override(opts));
}

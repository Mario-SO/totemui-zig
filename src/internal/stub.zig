//! What an unported component draws: its name, plainly marked as missing.
//!
//! A stub's file declares `pub const unfinished = true`, which the registry test counts. Delete
//! both together when you port the component.
const std = @import("std");
const dvui = @import("dvui");
const text = @import("text.zig");
const theme = @import("../theme.zig");

pub fn draw(src: std.lang.SourceLocation, name: []const u8, opts: dvui.Options) void {
    const message = dvui.currentWindow().arena().print("{s}: NOT PORTED YET", .{name}) catch name;
    text.draw(src, message, .{ .color = theme.tone(.red) }, opts);
}

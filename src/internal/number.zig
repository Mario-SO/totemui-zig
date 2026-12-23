//! Numbers as text.
const std = @import("std");
const dvui = @import("dvui");

/// Turns a value into text for one frame. Allocate from the arena, or return static text.
pub const Format = *const fn (arena: std.mem.Allocator, value: f64) std.mem.Allocator.Error![]const u8;

/// The shortest text that reads back as the same number: 70, 0.72, -3.
pub fn plain(arena: std.mem.Allocator, value: f64) std.mem.Allocator.Error![]const u8 {
    return arena.print("{d}", .{value});
}

/// Format on the frame's arena. Out of memory reads as a dash rather than as a wrong number.
pub fn text(format: ?Format, value: f64) []const u8 {
    const chosen = format orelse plain;
    return chosen(dvui.currentWindow().arena(), value) catch "-";
}

/// Digits after the decimal point in the shortest text of a number. Negative for round thousands.
pub fn places(value: f64) i32 {
    var buffer: [40]u8 = undefined;
    const digits = std.fmt.bufPrint(&buffer, "{e}", .{value}) catch return 0;
    const split = std.mem.findScalar(u8, digits, 'e') orelse return 0;
    const point = std.mem.findScalar(u8, digits[0..split], '.');
    const decimals: i32 = if (point) |at| @intCast(split - at - 1) else 0;
    return decimals - (std.fmt.parseInt(i32, digits[split + 1 ..], 10) catch 0);
}

test "places count the decimals that matter" {
    try std.testing.expectEqual(2, places(0.72));
    try std.testing.expectEqual(1, places(12.5));
    try std.testing.expectEqual(-2, places(300));
    try std.testing.expectEqual(9, places(1e-9));
}

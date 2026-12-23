//! Seconds as text and as pixels.
const std = @import("std");
const types = @import("../types.zig");
const range = @import("range.zig");

pub const Error = error{ InvalidWindow, NotFinite, OutOfMemory };

/// Elapsed labels use minutes and seconds. The caller supplies any direction or sign.
pub fn durationText(arena: std.mem.Allocator, seconds: f64) Error![]const u8 {
    if (!std.math.isFinite(seconds)) return error.NotFinite;
    const whole: u64 = @intFromFloat(@min(@floor(@abs(seconds)), 1e15));
    return arena.print("{d:0>2}:{d:0>2}", .{ whole / 60, whole % 60 });
}

/// Both endpoints occupy a pixel. The caller decides whether to omit offscreen events.
pub fn timePixel(time: f64, window: types.Interval, width: u31) Error!u31 {
    const span = window.end - window.start;
    if (!(span > 0 and std.math.isFinite(span) and std.math.isFinite(time))) return error.InvalidWindow;
    const fraction = std.math.clamp((time - window.start) / span, 0, 1);
    return @intFromFloat(range.round(fraction * @as(f64, @floatFromInt(width - 1))));
}

test "durations read as minutes and seconds" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    try std.testing.expectEqualStrings("00:24", try durationText(arena.allocator(), 24.9));
    try std.testing.expectEqualStrings("61:05", try durationText(arena.allocator(), -3665));
    try std.testing.expectError(error.NotFinite, durationText(arena.allocator(), std.math.nan(f64)));
}

test "both ends of a window have a pixel" {
    const window: types.Interval = .{ .start = 0, .end = 60 };
    try std.testing.expectEqual(0, try timePixel(-5, window, 181));
    try std.testing.expectEqual(90, try timePixel(30, window, 181));
    try std.testing.expectEqual(180, try timePixel(60, window, 181));
    try std.testing.expectError(error.InvalidWindow, timePixel(1, .{ .start = 2, .end = 2 }, 10));
}

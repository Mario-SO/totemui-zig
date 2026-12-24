//! Content centered on a point, as `translate(-50%, -50%)` does in CSS.
const std = @import("std");
const dvui = @import("dvui");
const layout = @import("../kit/layout.zig");

/// A container whose middle sits on a point of its parent, whatever size its content turns out to
/// have. It takes no room in the parent. The corner lands on a whole pixel, half ones going up.
pub fn centered(src: std.lang.SourceLocation, x: f32, y: f32, opts: dvui.Options) *layout.Flex {
    const id = dvui.parentGet().extendId(src, opts.idExtra());
    const size = dvui.minSizeGet(id) orelse dvui.Size{};
    var placed = opts;
    placed.rect = .{ .x = start(x, size.w), .y = start(y, size.h), .w = size.w, .h = size.h };
    return layout.row(src, .{}, placed);
}

/// The first pixel of something that is centered on a point.
pub fn start(middle: f32, length: f32) f32 {
    return @floor(middle - length / 2 + 0.5);
}

test "odd sizes round up" {
    try std.testing.expectEqual(59, start(64, 10));
    try std.testing.expectEqual(89, start(96, 15));
    try std.testing.expectEqual(36, start(40.5, 10));
}

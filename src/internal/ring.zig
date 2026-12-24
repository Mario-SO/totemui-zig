//! Circles for dials and radar plots, one logical pixel thick.
const std = @import("std");
const dvui = @import("dvui");
const pixels = @import("../kit/pixels.zig");

const number = pixels.number;

/// Paint a ring whose stroke is centered on `radius`. A curve has no whole-pixel shape, so its
/// steps are device pixels: as fine as the display allows, and still without blur.
pub fn draw(painter: *pixels.Painter, cx: anytype, cy: anytype, radius: anytype, color: dvui.Color) void {
    const s = painter.scale;
    if (!(s > 0)) return;
    const rows: Rows = .{
        .cx = number(cx) * s,
        .cy = number(cy) * s,
        .inner = @max(0, number(radius) - 0.5) * s,
        .outer = @max(0, number(radius) + 0.5) * s,
    };
    var y = @floor(rows.cy - rows.outer);
    while (y < rows.cy + rows.outer) : (y += 1) for (rows.runs(y)) |run| {
        painter.rect(run.start / s, y / s, (run.end - run.start) / s, 1 / s, color);
    };
}

const Run = struct { start: f32, end: f32 };

/// The device pixels of a ring, row by row. A pixel belongs to it when its middle does.
const Rows = struct {
    cx: f32,
    cy: f32,
    inner: f32,
    outer: f32,

    /// The left and the right arc. Where they meet, each stops at the middle.
    fn runs(rows: Rows, y: f32) [2]Run {
        const dy = y + 0.5 - rows.cy;
        const far = reach(rows.outer, dy) orelse return @splat(.{ .start = 0, .end = 0 });
        const middle = @round(rows.cx);
        const near = reach(rows.inner, dy);
        return .{
            .{
                .start = @ceil(rows.cx - far - 0.5),
                .end = if (near) |x| @ceil(rows.cx - x - 0.5) else middle,
            },
            .{
                .start = if (near) |x| @floor(rows.cx + x - 0.5) + 1 else middle,
                .end = @floor(rows.cx + far - 0.5) + 1,
            },
        };
    }

    fn reach(radius: f32, dy: f32) ?f32 {
        const square = radius * radius - dy * dy;
        return if (square > 0) @sqrt(square) else null;
    }
};

test "a ring is symmetric and one pixel thick" {
    // A radius of 3.5 around the corner of four pixels.
    const rows: Rows = .{ .cx = 4, .cy = 4, .inner = 3, .outer = 4 };
    const top = rows.runs(0);
    try std.testing.expectEqual(Run{ .start = 2, .end = 4 }, top[0]);
    try std.testing.expectEqual(Run{ .start = 4, .end = 6 }, top[1]);
    const side = rows.runs(3);
    try std.testing.expectEqual(Run{ .start = 0, .end = 1 }, side[0]);
    try std.testing.expectEqual(Run{ .start = 7, .end = 8 }, side[1]);
    try std.testing.expectEqual(rows.runs(1), rows.runs(6));
}
